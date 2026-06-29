defmodule SymphonyElixir.Linear.Client do
  @moduledoc """
  Thin Linear GraphQL client for polling candidate issues.
  """

  require Logger
  alias SymphonyElixir.{Config, Linear.Issue}

  @issue_page_size 50
  @max_error_body_log_bytes 1_000

  @query_by_project """
  query SymphonyLinearPoll($projectSlug: String!, $stateNames: [String!]!, $first: Int!, $relationFirst: Int!, $after: String) {
    issues(filter: {project: {slugId: {eq: $projectSlug}}, state: {name: {in: $stateNames}}}, first: $first, after: $after) {
      nodes {
        id
        identifier
        title
        description
        priority
        state {
          name
        }
        branchName
        url
        assignee {
          id
        }
        labels {
          nodes {
            name
          }
        }
        inverseRelations(first: $relationFirst) {
          nodes {
            type
            issue {
              id
              identifier
              state {
                name
              }
            }
          }
        }
        createdAt
        updatedAt
      }
      pageInfo {
        hasNextPage
        endCursor
      }
    }
  }
  """

  @query_by_team """
  query SymphonyLinearPollByTeam($teamKey: String!, $stateNames: [String!]!, $first: Int!, $relationFirst: Int!, $after: String) {
    issues(filter: {team: {key: {eq: $teamKey}}, state: {name: {in: $stateNames}}}, first: $first, after: $after) {
      nodes {
        id
        identifier
        title
        description
        priority
        state {
          name
        }
        branchName
        url
        assignee {
          id
        }
        labels {
          nodes {
            name
          }
        }
        inverseRelations(first: $relationFirst) {
          nodes {
            type
            issue {
              id
              identifier
              state {
                name
              }
            }
          }
        }
        createdAt
        updatedAt
      }
      pageInfo {
        hasNextPage
        endCursor
      }
    }
  }
  """

  @query_by_ids """
  query SymphonyLinearIssuesById($ids: [ID!]!, $first: Int!, $relationFirst: Int!) {
    issues(filter: {id: {in: $ids}}, first: $first) {
      nodes {
        id
        identifier
        title
        description
        priority
        state {
          name
        }
        branchName
        url
        assignee {
          id
        }
        labels {
          nodes {
            name
          }
        }
        inverseRelations(first: $relationFirst) {
          nodes {
            type
            issue {
              id
              identifier
              state {
                name
              }
            }
          }
        }
        createdAt
        updatedAt
      }
    }
  }
  """

  @viewer_query """
  query SymphonyLinearViewer {
    viewer {
      id
    }
  }
  """

  @spec fetch_candidate_issues() :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_candidate_issues do
    cond do
      is_nil(Config.linear_api_token()) ->
        {:error, :missing_linear_api_token}

      true ->
        with {:ok, scope} <- linear_scope_filter(),
             {:ok, assignee_filter} <- routing_assignee_filter() do
          do_fetch_by_states(scope, Config.linear_active_states(), assignee_filter,
            candidate_filter?: true
          )
        end
    end
  end

  @spec fetch_issues_by_states([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issues_by_states(state_names) when is_list(state_names) do
    normalized_states = Enum.map(state_names, &to_string/1) |> Enum.uniq()

    if normalized_states == [] do
      {:ok, []}
    else
      cond do
        is_nil(Config.linear_api_token()) ->
          {:error, :missing_linear_api_token}

        true ->
          with {:ok, scope} <- linear_scope_filter() do
            do_fetch_by_states(scope, normalized_states, nil)
          end
      end
    end
  end

  @spec fetch_issue_states_by_ids([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issue_states_by_ids(issue_ids) when is_list(issue_ids) do
    ids = Enum.uniq(issue_ids)

    case ids do
      [] ->
        {:ok, []}

      ids ->
        with {:ok, assignee_filter} <- routing_assignee_filter() do
          do_fetch_issue_states(ids, assignee_filter)
        end
    end
  end

  @spec graphql(String.t(), map(), keyword()) :: {:ok, map()} | {:error, term()}
  def graphql(query, variables \\ %{}, opts \\ [])
      when is_binary(query) and is_map(variables) and is_list(opts) do
    payload = build_graphql_payload(query, variables, Keyword.get(opts, :operation_name))
    request_fun = Keyword.get(opts, :request_fun, &post_graphql_request/2)

    with {:ok, headers} <- graphql_headers(),
         {:ok, %{status: 200, body: body}} <- request_fun.(payload, headers) do
      {:ok, body}
    else
      {:ok, response} ->
        Logger.error(
          "Linear GraphQL request failed status=#{response.status}" <>
            linear_error_context(payload, response)
        )

        {:error, linear_api_status_reason(response)}

      {:error, reason} ->
        Logger.error("Linear GraphQL request failed: #{inspect(reason)}")
        {:error, {:linear_api_request, reason}}
    end
  end

  @doc false
  @spec normalize_issue_for_test(map()) :: Issue.t() | nil
  def normalize_issue_for_test(issue) when is_map(issue) do
    normalize_issue(issue, nil)
  end

  @doc false
  @spec normalize_issue_for_test(map(), String.t() | nil) :: Issue.t() | nil
  def normalize_issue_for_test(issue, assignee) when is_map(issue) do
    assignee_filter =
      case assignee do
        value when is_binary(value) ->
          case build_assignee_filter(value) do
            {:ok, filter} -> filter
            {:error, _reason} -> nil
          end

        _ ->
          nil
      end

    normalize_issue(issue, assignee_filter)
  end

  @doc false
  @spec next_page_cursor_for_test(map()) :: {:ok, String.t()} | :done | {:error, term()}
  def next_page_cursor_for_test(page_info) when is_map(page_info), do: next_page_cursor(page_info)

  @doc false
  @spec merge_issue_pages_for_test([[Issue.t()]]) :: [Issue.t()]
  def merge_issue_pages_for_test(issue_pages) when is_list(issue_pages) do
    issue_pages
    |> Enum.reduce([], &prepend_page_issues/2)
    |> finalize_paginated_issues()
  end

  @doc false
  @spec candidate_visible_for_test(Issue.t()) :: boolean()
  def candidate_visible_for_test(%Issue{} = issue), do: candidate_visible?(issue)

  defp do_fetch_by_states(scope, state_names, assignee_filter, opts \\ []) do
    do_fetch_by_states_page(scope, state_names, assignee_filter, nil, [], opts)
  end

  defp do_fetch_by_states_page(scope, state_names, assignee_filter, after_cursor, acc_issues, opts) do
    candidate_filter? = Keyword.get(opts, :candidate_filter?, false)

    with {:ok, body} <-
           graphql(
             scope_query(scope),
             scope_variables(scope, state_names, after_cursor)
           ),
         {:ok, issues, page_info} <- decode_linear_page_response(body, assignee_filter) do
      issues = maybe_filter_candidate_issues(issues, candidate_filter?)
      updated_acc = prepend_page_issues(issues, acc_issues)

      case next_page_cursor(page_info) do
        {:ok, next_cursor} ->
          do_fetch_by_states_page(
            scope,
            state_names,
            assignee_filter,
            next_cursor,
            updated_acc,
            opts
          )

        :done ->
          {:ok, finalize_paginated_issues(updated_acc)}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp prepend_page_issues(issues, acc_issues) when is_list(issues) and is_list(acc_issues) do
    Enum.reverse(issues, acc_issues)
  end

  defp finalize_paginated_issues(acc_issues) when is_list(acc_issues), do: Enum.reverse(acc_issues)

  defp do_fetch_issue_states(ids, assignee_filter) do
    case graphql(@query_by_ids, %{
           ids: ids,
           first: Enum.min([length(ids), @issue_page_size]),
           relationFirst: @issue_page_size
         }) do
      {:ok, body} ->
        decode_linear_response(body, assignee_filter)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp build_graphql_payload(query, variables, operation_name) do
    %{
      "query" => query,
      "variables" => variables
    }
    |> maybe_put_operation_name(operation_name)
  end

  defp maybe_put_operation_name(payload, operation_name) when is_binary(operation_name) do
    trimmed = String.trim(operation_name)

    if trimmed == "" do
      payload
    else
      Map.put(payload, "operationName", trimmed)
    end
  end

  defp maybe_put_operation_name(payload, _operation_name), do: payload

  defp linear_error_context(payload, response) when is_map(payload) do
    operation_name =
      case Map.get(payload, "operationName") do
        name when is_binary(name) and name != "" -> " operation=#{name}"
        _ -> ""
      end

    body =
      response
      |> Map.get(:body)
      |> summarize_error_body()

    operation_name <> " body=" <> body
  end

  defp linear_api_status_reason(%{status: status} = response) do
    if linear_rate_limited?(response) do
      {:linear_rate_limited, status}
    else
      {:linear_api_status, status}
    end
  end

  defp linear_rate_limited?(%{body: body}) when is_binary(body) do
    normalized =
      body
      |> String.upcase()
      |> String.replace(" ", "")

    String.contains?(normalized, "RATELIMITED") or String.contains?(normalized, "\"STATUSCODE\":429")
  end

  defp linear_rate_limited?(%{body: %{"errors" => errors}}) when is_list(errors) do
    Enum.any?(errors, &linear_rate_limit_error?/1)
  end

  defp linear_rate_limited?(%{body: body}) when is_map(body) do
    linear_rate_limit_error?(body) or linear_rate_limited_in_values?(Map.values(body))
  end

  defp linear_rate_limited?(_response), do: false

  defp linear_rate_limited_in_values?(values) when is_list(values) do
    Enum.any?(values, fn
      value when is_map(value) -> linear_rate_limited?(%{body: value})
      value when is_list(value) -> linear_rate_limited_in_values?(value)
      _ -> false
    end)
  end

  defp linear_rate_limit_error?(%{"extensions" => extensions}) when is_map(extensions) do
    linear_rate_limit_extensions?(extensions)
  end

  defp linear_rate_limit_error?(%{extensions: extensions}) when is_map(extensions) do
    linear_rate_limit_extensions?(extensions)
  end

  defp linear_rate_limit_error?(%{"statusCode" => 429}), do: true
  defp linear_rate_limit_error?(%{statusCode: 429}), do: true
  defp linear_rate_limit_error?(_payload), do: false

  defp linear_rate_limit_extensions?(extensions) when is_map(extensions) do
    Map.get(extensions, "code") == "RATELIMITED" or
      Map.get(extensions, :code) == "RATELIMITED" or
      Map.get(extensions, "statusCode") == 429 or
      Map.get(extensions, :statusCode) == 429
  end

  defp summarize_error_body(body) when is_binary(body) do
    body
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> truncate_error_body()
    |> inspect()
  end

  defp summarize_error_body(body) do
    body
    |> inspect(limit: 20, printable_limit: @max_error_body_log_bytes)
    |> truncate_error_body()
  end

  defp truncate_error_body(body) when is_binary(body) do
    if byte_size(body) > @max_error_body_log_bytes do
      binary_part(body, 0, @max_error_body_log_bytes) <> "...<truncated>"
    else
      body
    end
  end

  defp graphql_headers do
    case Config.linear_api_token() do
      nil ->
        {:error, :missing_linear_api_token}

      token ->
        {:ok,
         [
           {"Authorization", token},
           {"Content-Type", "application/json"}
         ]}
    end
  end

  defp post_graphql_request(payload, headers) do
    Req.post(Config.linear_endpoint(),
      headers: headers,
      json: payload,
      connect_options: [timeout: 30_000]
    )
  end

  defp decode_linear_response(%{"data" => %{"issues" => %{"nodes" => nodes}}}, assignee_filter) do
    issues =
      nodes
      |> Enum.map(&normalize_issue(&1, assignee_filter))
      |> Enum.reject(&is_nil(&1))

    {:ok, issues}
  end

  defp decode_linear_response(%{"errors" => errors}, _assignee_filter) do
    {:error, {:linear_graphql_errors, errors}}
  end

  defp decode_linear_response(_unknown, _assignee_filter) do
    {:error, :linear_unknown_payload}
  end

  defp decode_linear_page_response(
         %{
           "data" => %{
             "issues" => %{
               "nodes" => nodes,
               "pageInfo" => %{"hasNextPage" => has_next_page, "endCursor" => end_cursor}
             }
           }
         },
         assignee_filter
       ) do
    with {:ok, issues} <- decode_linear_response(%{"data" => %{"issues" => %{"nodes" => nodes}}}, assignee_filter) do
      {:ok, issues, %{has_next_page: has_next_page == true, end_cursor: end_cursor}}
    end
  end

  defp decode_linear_page_response(response, assignee_filter), do: decode_linear_response(response, assignee_filter)

  defp next_page_cursor(%{has_next_page: true, end_cursor: end_cursor})
       when is_binary(end_cursor) and byte_size(end_cursor) > 0 do
    {:ok, end_cursor}
  end

  defp next_page_cursor(%{has_next_page: true}), do: {:error, :linear_missing_end_cursor}
  defp next_page_cursor(_), do: :done

  defp normalize_issue(issue, assignee_filter) when is_map(issue) do
    assignee = issue["assignee"]

    %Issue{
      id: issue["id"],
      identifier: issue["identifier"],
      title: issue["title"],
      description: issue["description"],
      priority: parse_priority(issue["priority"]),
      state: get_in(issue, ["state", "name"]),
      branch_name: issue["branchName"],
      url: issue["url"],
      assignee_id: assignee_field(assignee, "id"),
      blocked_by: extract_blockers(issue),
      labels: extract_labels(issue),
      assigned_to_worker: assigned_to_worker?(assignee, assignee_filter),
      created_at: parse_datetime(issue["createdAt"]),
      updated_at: parse_datetime(issue["updatedAt"])
    }
  end

  defp normalize_issue(_issue, _assignee_filter), do: nil

  defp assignee_field(%{} = assignee, field) when is_binary(field), do: assignee[field]
  defp assignee_field(_assignee, _field), do: nil

  defp assigned_to_worker?(_assignee, nil), do: true

  defp assigned_to_worker?(%{} = assignee, %{match_values: match_values})
       when is_struct(match_values, MapSet) do
    assignee
    |> assignee_id()
    |> then(fn
      nil -> false
      assignee_id -> MapSet.member?(match_values, assignee_id)
    end)
  end

  defp assigned_to_worker?(_assignee, _assignee_filter), do: false

  defp assignee_id(%{} = assignee), do: normalize_assignee_match_value(assignee["id"])

  defp routing_assignee_filter do
    case Config.linear_assignee() do
      nil ->
        {:ok, nil}

      assignee ->
        build_assignee_filter(assignee)
    end
  end

  defp build_assignee_filter(assignee) when is_binary(assignee) do
    case normalize_assignee_match_value(assignee) do
      nil ->
        {:ok, nil}

      "me" ->
        resolve_viewer_assignee_filter()

      normalized ->
        {:ok, %{configured_assignee: assignee, match_values: MapSet.new([normalized])}}
    end
  end

  defp resolve_viewer_assignee_filter do
    case graphql(@viewer_query, %{}) do
      {:ok, %{"data" => %{"viewer" => viewer}}} when is_map(viewer) ->
        case assignee_id(viewer) do
          nil ->
            {:error, :missing_linear_viewer_identity}

          viewer_id ->
            {:ok, %{configured_assignee: "me", match_values: MapSet.new([viewer_id])}}
        end

      {:ok, _body} ->
        {:error, :missing_linear_viewer_identity}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp normalize_assignee_match_value(value) when is_binary(value) do
    case value |> String.trim() do
      "" -> nil
      normalized -> normalized
    end
  end

  defp normalize_assignee_match_value(_value), do: nil

  defp linear_scope_filter do
    case Config.linear_scope() do
      {:project, project_slug} when is_binary(project_slug) -> {:ok, {:project, project_slug}}
      {:team, team_key} when is_binary(team_key) -> {:ok, {:team, team_key}}
      _ -> {:error, :missing_linear_scope}
    end
  end

  defp scope_query({:project, _project_slug}), do: @query_by_project
  defp scope_query({:team, _team_key}), do: @query_by_team

  defp scope_variables({:project, project_slug}, state_names, after_cursor) do
    %{
      projectSlug: project_slug,
      stateNames: state_names,
      first: @issue_page_size,
      relationFirst: @issue_page_size,
      after: after_cursor
    }
  end

  defp scope_variables({:team, team_key}, state_names, after_cursor) do
    %{
      teamKey: team_key,
      stateNames: state_names,
      first: @issue_page_size,
      relationFirst: @issue_page_size,
      after: after_cursor
    }
  end

  defp maybe_filter_candidate_issues(issues, true) when is_list(issues) do
    Enum.filter(issues, &candidate_visible?/1)
  end

  defp maybe_filter_candidate_issues(issues, _candidate_filter?), do: issues

  defp candidate_visible?(%Issue{} = issue) do
    issue.assigned_to_worker and
      has_required_labels?(issue) and
      not excluded_by_label?(issue) and
      not excluded_by_text?(issue) and
      not blocked_by_open_issue?(issue)
  end

  defp has_required_labels?(%Issue{labels: labels}) do
    issue_labels = MapSet.new(labels || [])

    Config.linear_required_labels()
    |> normalize_filter_values()
    |> Enum.all?(&MapSet.member?(issue_labels, &1))
  end

  defp excluded_by_label?(%Issue{labels: labels}) do
    issue_labels = MapSet.new(labels || [])

    Config.linear_excluded_labels()
    |> normalize_filter_values()
    |> Enum.any?(&MapSet.member?(issue_labels, &1))
  end

  defp excluded_by_text?(%Issue{} = issue) do
    Config.linear_excluded_text_terms()
    |> normalize_filter_values()
    |> Enum.any?(fn term ->
      excluded_title_term?(issue.title, term) or excluded_description_marker?(issue.description, term)
    end)
  end

  defp excluded_title_term?(title, term) when is_binary(term) do
    case normalize_text(title) do
      nil -> false
      normalized_title -> String.contains?(normalized_title, term)
    end
  end

  defp excluded_title_term?(_title, _term), do: false

  defp excluded_description_marker?(description, term)
       when is_binary(description) and is_binary(term) do
    description
    |> String.split(~r/\R/, trim: true)
    |> Enum.map(&normalize_text/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.any?(fn line ->
      String.starts_with?(line, "#{term}:") or
        String.starts_with?(line, "[#{term}]") or
        String.starts_with?(line, "(#{term})") or
        String.contains?(line, "mode: #{term}") or
        String.contains?(line, "channel: #{term}")
    end)
  end

  defp excluded_description_marker?(_description, _term), do: false

  defp blocked_by_open_issue?(%Issue{blocked_by: blocked_by}) when is_list(blocked_by) do
    terminal_states =
      Config.linear_terminal_states()
      |> normalize_filter_values()
      |> MapSet.new()

    Enum.any?(blocked_by, fn
      %{state: state} ->
        case normalize_text(state) do
          nil -> true
          normalized_state -> not MapSet.member?(terminal_states, normalized_state)
        end

      _ ->
        true
    end)
  end

  defp blocked_by_open_issue?(_issue), do: false

  defp normalize_filter_values(values) when is_list(values) do
    values
    |> Enum.map(&normalize_text/1)
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_filter_values(_values), do: []

  defp normalize_text(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "" -> nil
      normalized -> normalized
    end
  end

  defp normalize_text(_value), do: nil

  defp extract_labels(%{"labels" => %{"nodes" => labels}}) when is_list(labels) do
    labels
    |> Enum.map(& &1["name"])
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&String.downcase/1)
  end

  defp extract_labels(_), do: []

  defp extract_blockers(%{"inverseRelations" => %{"nodes" => inverse_relations}})
       when is_list(inverse_relations) do
    inverse_relations
    |> Enum.flat_map(fn
      %{"type" => relation_type, "issue" => blocker_issue}
      when is_binary(relation_type) and is_map(blocker_issue) ->
        if String.downcase(String.trim(relation_type)) == "blocks" do
          [
            %{
              id: blocker_issue["id"],
              identifier: blocker_issue["identifier"],
              state: get_in(blocker_issue, ["state", "name"])
            }
          ]
        else
          []
        end

      _ ->
        []
    end)
  end

  defp extract_blockers(_), do: []

  defp parse_datetime(nil), do: nil

  defp parse_datetime(raw) do
    case DateTime.from_iso8601(raw) do
      {:ok, dt, _offset} -> dt
      _ -> nil
    end
  end

  defp parse_priority(priority) when is_integer(priority), do: priority
  defp parse_priority(_priority), do: nil
end
