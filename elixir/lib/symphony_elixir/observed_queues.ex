defmodule SymphonyElixir.ObservedQueues do
  @moduledoc """
  Builds dashboard-visible queue snapshots for blocked auto work and human waiting work.
  """

  alias SymphonyElixir.{Config, Linear.Issue}

  @manual_step_labels MapSet.new(["step:40"])

  @type blocker_payload :: %{
          identifier: String.t() | nil,
          state: String.t() | nil
        }

  @type queue_entry :: %{
          issue_id: String.t() | nil,
          issue_identifier: String.t() | nil,
          title: String.t() | nil,
          url: String.t() | nil,
          priority: integer() | nil,
          labels: [String.t()],
          state: String.t() | nil,
          reason: String.t(),
          blocked_by: [blocker_payload()]
        }

  @type t :: %{
          blocked_auto: [queue_entry()],
          human_waiting: [queue_entry()]
        }

  @spec empty() :: t()
  def empty do
    %{blocked_auto: [], human_waiting: []}
  end

  @spec build([Issue.t()]) :: t()
  def build(issues) when is_list(issues) do
    filtered_issues = Enum.filter(issues, &match?(%Issue{}, &1))

    %{
      blocked_auto:
        filtered_issues
        |> Enum.filter(&blocked_auto_issue?/1)
        |> sort_issues()
        |> Enum.map(&queue_entry(&1, blocked_auto_reason(&1))),
      human_waiting:
        filtered_issues
        |> Enum.filter(&human_waiting_issue?/1)
        |> sort_issues()
        |> Enum.map(&queue_entry(&1, human_waiting_reason(&1)))
    }
  end

  def build(_issues), do: empty()

  defp queue_entry(%Issue{} = issue, reason) do
    %{
      issue_id: issue.id,
      issue_identifier: issue.identifier,
      title: issue.title,
      url: issue.url,
      priority: issue.priority,
      labels: issue.labels || [],
      state: issue.state,
      reason: reason,
      blocked_by: Enum.map(issue.blocked_by || [], &blocker_payload/1)
    }
  end

  defp blocker_payload(%{} = blocker) do
    %{
      identifier: Map.get(blocker, :identifier) || Map.get(blocker, "identifier"),
      state: Map.get(blocker, :state) || Map.get(blocker, "state")
    }
  end

  defp blocked_auto_issue?(%Issue{} = issue) do
    active_issue_state?(issue.state) and
      has_required_labels?(issue) and
      not excluded_by_label?(issue) and
      blocked_by_open_issue?(issue)
  end

  defp human_waiting_issue?(%Issue{} = issue) do
    waiting_issue_state?(issue.state) and
      (manual_signal_label(issue) != nil or manual_step_label(issue) != nil)
  end

  defp blocked_auto_reason(%Issue{} = issue) do
    summarize_blockers(issue.blocked_by)
  end

  defp human_waiting_reason(%Issue{} = issue) do
    manual_signal_label(issue) || manual_step_label(issue) || "human handoff"
  end

  defp summarize_blockers(blocked_by) when is_list(blocked_by) do
    displays =
      blocked_by
      |> Enum.map(&blocker_display/1)
      |> Enum.reject(&is_nil/1)

    case displays do
      [] ->
        "Blocked"

      [single] ->
        "Blocked by " <> single

      _ ->
        "Blocked by " <> Enum.join(displays, ", ")
    end
  end

  defp summarize_blockers(_blocked_by), do: "Blocked"

  defp blocker_display(%{} = blocker) do
    identifier = Map.get(blocker, :identifier) || Map.get(blocker, "identifier")
    state = Map.get(blocker, :state) || Map.get(blocker, "state")

    cond do
      present?(identifier) and present?(state) -> "#{identifier} (#{state})"
      present?(identifier) -> identifier
      present?(state) -> state
      true -> nil
    end
  end

  defp sort_issues(issues) do
    Enum.sort_by(issues, fn
      %Issue{} = issue ->
        {updated_at_sort_key(issue), priority_rank(issue.priority), issue.identifier || issue.id || ""}

      _ ->
        {0, 5, ""}
    end)
  end

  defp updated_at_sort_key(%Issue{updated_at: %DateTime{} = updated_at}) do
    -DateTime.to_unix(updated_at, :microsecond)
  end

  defp updated_at_sort_key(%Issue{created_at: %DateTime{} = created_at}) do
    -DateTime.to_unix(created_at, :microsecond)
  end

  defp updated_at_sort_key(_issue), do: 0

  defp priority_rank(priority) when is_integer(priority) and priority in 1..4, do: priority
  defp priority_rank(_priority), do: 5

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

      %{"state" => state} ->
        case normalize_text(state) do
          nil -> true
          normalized_state -> not MapSet.member?(terminal_states, normalized_state)
        end

      _ ->
        true
    end)
  end

  defp blocked_by_open_issue?(_issue), do: false

  defp waiting_issue_state?(state_name) when is_binary(state_name) do
    normalize_text(state_name) == "waiting"
  end

  defp waiting_issue_state?(_state_name), do: false

  defp active_issue_state?(state_name) when is_binary(state_name) do
    Config.linear_active_states()
    |> normalize_filter_values()
    |> MapSet.new()
    |> MapSet.member?(normalize_text(state_name))
  end

  defp active_issue_state?(_state_name), do: false

  defp manual_signal_label(%Issue{labels: labels}) do
    manual_labels =
      Config.linear_excluded_labels()
      |> normalize_filter_values()
      |> MapSet.new()

    Enum.find(labels || [], fn label ->
      MapSet.member?(manual_labels, normalize_text(label))
    end)
  end

  defp manual_step_label(%Issue{labels: labels}) do
    Enum.find(labels || [], fn label ->
      MapSet.member?(@manual_step_labels, normalize_text(label))
    end)
  end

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

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_value), do: false
end
