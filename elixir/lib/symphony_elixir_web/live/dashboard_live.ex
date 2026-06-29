defmodule SymphonyElixirWeb.DashboardLive do
  @moduledoc """
  Live observability dashboard for Symphony.
  """

  use Phoenix.LiveView, layout: {SymphonyElixirWeb.Layouts, :app}

  alias SymphonyElixirWeb.{Endpoint, ObservabilityPubSub, Presenter}
  @runtime_tick_ms 1_000

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:payload, load_payload())
      |> assign(:now, DateTime.utc_now())

    if connected?(socket) do
      :ok = ObservabilityPubSub.subscribe()
      schedule_runtime_tick()
    end

    {:ok, socket}
  end

  @impl true
  def handle_info(:runtime_tick, socket) do
    schedule_runtime_tick()
    {:noreply, assign(socket, :now, DateTime.utc_now())}
  end

  @impl true
  def handle_info(:observability_updated, socket) do
    {:noreply,
     socket
     |> assign(:payload, load_payload())
     |> assign(:now, DateTime.utc_now())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <section class="dashboard-shell">
      <header class="hero-card">
        <div class="hero-grid">
          <div>
            <p class="eyebrow">
              Symphony Observability
            </p>
            <h1 class="hero-title">
              Operations Dashboard
            </h1>
            <p class="hero-copy">
              Current state, retry pressure, token usage, and orchestration health for the active Symphony runtime.
            </p>
            <%= if @payload[:project] do %>
              <div class="hero-meta">
                <span class="hero-meta-label">
                  <%= project_scope_label(@payload.project) %>
                </span>
                <%= if project_url(@payload.project) do %>
                  <a
                    class="hero-project-link"
                    href={project_url(@payload.project)}
                    target="_blank"
                    rel="noreferrer"
                  >
                    <%= project_scope_name(@payload.project) %>
                  </a>
                <% else %>
                  <span class="hero-project-link"><%= project_scope_name(@payload.project) %></span>
                <% end %>
              </div>
            <% end %>
          </div>

          <div class="status-stack">
            <span class="status-badge status-badge-live">
              <span class="status-badge-dot"></span>
              Live
            </span>
            <span class="status-badge status-badge-offline">
              <span class="status-badge-dot"></span>
              Offline
            </span>
          </div>
        </div>
      </header>

      <%= if @payload[:error] do %>
        <section class="error-card">
          <h2 class="error-title">
            Snapshot unavailable
          </h2>
          <p class="error-copy">
            <strong><%= @payload.error.code %>:</strong> <%= @payload.error.message %>
          </p>
        </section>
      <% else %>
        <section class="metric-grid">
          <article class="metric-card">
            <p class="metric-label">Running</p>
            <p class="metric-value numeric"><%= @payload.counts.running %></p>
            <p class="metric-detail">Active issue sessions in the current runtime.</p>
          </article>

          <article class="metric-card">
            <p class="metric-label">Retrying</p>
            <p class="metric-value numeric"><%= @payload.counts.retrying %></p>
            <p class="metric-detail">Issues waiting for the next retry window.</p>
          </article>

          <article class="metric-card">
            <p class="metric-label">Blocked auto</p>
            <p class="metric-value numeric"><%= @payload.counts.blocked_auto %></p>
            <p class="metric-detail">Auto issues in active states that are gated by open blockers.</p>
          </article>

          <article class="metric-card">
            <p class="metric-label">Human waiting</p>
            <p class="metric-value numeric"><%= @payload.counts.human_waiting %></p>
            <p class="metric-detail">Manual or offline work currently parked in <code>Waiting</code>.</p>
          </article>

          <article class="metric-card">
            <p class="metric-label">Total tokens</p>
            <p class="metric-value numeric"><%= format_int(@payload.codex_totals.total_tokens) %></p>
            <p class="metric-detail numeric">
              In <%= format_int(@payload.codex_totals.input_tokens) %> / Out <%= format_int(@payload.codex_totals.output_tokens) %>
            </p>
          </article>

          <article class="metric-card">
            <p class="metric-label">Runtime</p>
            <p class="metric-value numeric"><%= format_runtime_seconds(total_runtime_seconds(@payload, @now)) %></p>
            <p class="metric-detail">Total Codex runtime across completed and active sessions.</p>
          </article>
        </section>

        <section class="section-card">
          <div class="section-header">
            <div>
              <h2 class="section-title">Rate limits</h2>
              <p class="section-copy">Latest upstream rate-limit snapshot, when available.</p>
            </div>
          </div>

          <pre class="code-panel"><%= pretty_value(@payload.rate_limits) %></pre>
        </section>

        <section class="section-card">
          <div class="section-header">
            <div>
              <h2 class="section-title">Running sessions</h2>
              <p class="section-copy">Active issues, last known agent activity, and token usage.</p>
            </div>
          </div>

          <%= if @payload.running == [] do %>
            <p class="empty-state">No active sessions.</p>
          <% else %>
            <div class="table-wrap">
              <table class="data-table data-table-running">
                <colgroup>
                  <col style="width: 18rem;" />
                  <col style="width: 8rem;" />
                  <col style="width: 7.5rem;" />
                  <col style="width: 8.5rem;" />
                  <col />
                  <col style="width: 10rem;" />
                </colgroup>
                <thead>
                  <tr>
                    <th>Issue</th>
                    <th>State</th>
                    <th>Session</th>
                    <th>Runtime / turns</th>
                    <th>Codex update</th>
                    <th>Tokens</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={entry <- @payload.running}>
                    <td>
                      <div class="issue-stack">
                        <div class="issue-line">
                          <span class="issue-id"><%= entry.issue_identifier %></span>
                          <span :if={entry[:priority]} class="issue-pill issue-pill-priority">
                            <%= priority_label(entry[:priority]) %>
                          </span>
                        </div>
                        <span :if={entry[:title]} class="issue-title"><%= entry[:title] %></span>
                        <div :if={(entry[:labels] || []) != []} class="issue-meta">
                          <span :for={label <- entry[:labels] || []} class="issue-pill"><%= label %></span>
                        </div>
                        <div class="issue-links">
                          <a
                            :if={entry[:url]}
                            class="issue-link"
                            href={entry[:url]}
                            target="_blank"
                            rel="noreferrer"
                          >
                            Open in Linear
                          </a>
                          <a class="issue-link" href={"/api/v1/#{entry.issue_identifier}"}>JSON details</a>
                        </div>
                      </div>
                    </td>
                    <td>
                      <span class={state_badge_class(entry.state)}>
                        <%= entry.state %>
                      </span>
                    </td>
                    <td>
                      <div class="session-stack">
                        <%= if entry.session_id do %>
                          <button
                            type="button"
                            class="subtle-button"
                            data-label="Copy ID"
                            data-copy={entry.session_id}
                            onclick="navigator.clipboard.writeText(this.dataset.copy); this.textContent = 'Copied'; clearTimeout(this._copyTimer); this._copyTimer = setTimeout(() => { this.textContent = this.dataset.label }, 1200);"
                          >
                            Copy ID
                          </button>
                        <% else %>
                          <span class="muted">n/a</span>
                        <% end %>
                      </div>
                    </td>
                    <td class="numeric"><%= format_runtime_and_turns(entry.started_at, entry.turn_count, @now) %></td>
                    <td>
                      <div class="detail-stack">
                        <span
                          class="event-text"
                          title={entry.last_message || to_string(entry.last_event || "n/a")}
                        ><%= entry.last_message || to_string(entry.last_event || "n/a") %></span>
                        <span class="muted event-meta">
                          <%= entry.last_event || "n/a" %>
                          <%= if entry.last_event_at do %>
                            · <span class="mono numeric"><%= entry.last_event_at %></span>
                          <% end %>
                        </span>
                      </div>
                    </td>
                    <td>
                      <div class="token-stack numeric">
                        <span>Total: <%= format_int(entry.tokens.total_tokens) %></span>
                        <span class="muted">In <%= format_int(entry.tokens.input_tokens) %> / Out <%= format_int(entry.tokens.output_tokens) %></span>
                      </div>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% end %>
        </section>

        <section class="section-card">
          <div class="section-header">
            <div>
              <h2 class="section-title">Retry queue</h2>
              <p class="section-copy">Issues waiting for the next retry window.</p>
            </div>
          </div>

          <%= if @payload.retrying == [] do %>
            <p class="empty-state">No issues are currently backing off.</p>
          <% else %>
            <div class="table-wrap">
              <table class="data-table" style="min-width: 680px;">
                <thead>
                  <tr>
                    <th>Issue</th>
                    <th>Attempt</th>
                    <th>Due at</th>
                    <th>Error</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={entry <- @payload.retrying}>
                    <td>
                      <div class="issue-stack">
                        <div class="issue-line">
                          <span class="issue-id"><%= entry.issue_identifier %></span>
                          <span :if={entry[:priority]} class="issue-pill issue-pill-priority">
                            <%= priority_label(entry[:priority]) %>
                          </span>
                        </div>
                        <span :if={entry[:title]} class="issue-title"><%= entry[:title] %></span>
                        <div :if={(entry[:labels] || []) != []} class="issue-meta">
                          <span :for={label <- entry[:labels] || []} class="issue-pill"><%= label %></span>
                        </div>
                        <div class="issue-links">
                          <a
                            :if={entry[:url]}
                            class="issue-link"
                            href={entry[:url]}
                            target="_blank"
                            rel="noreferrer"
                          >
                            Open in Linear
                          </a>
                          <a class="issue-link" href={"/api/v1/#{entry.issue_identifier}"}>JSON details</a>
                        </div>
                      </div>
                    </td>
                    <td><%= entry.attempt %></td>
                    <td class="mono"><%= entry.due_at || "n/a" %></td>
                    <td><%= entry.error || "n/a" %></td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% end %>
        </section>

        <section class="section-card">
          <div class="section-header">
            <div>
              <h2 class="section-title">Blocked auto queue</h2>
              <p class="section-copy">Auto-executable issues that are armed but still blocked by open human or upstream tasks.</p>
            </div>
          </div>

          <%= if @payload.blocked_auto == [] do %>
            <p class="empty-state">No blocked auto issues are currently waiting on blockers.</p>
          <% else %>
            <div class="table-wrap">
              <table class="data-table" style="min-width: 760px;">
                <thead>
                  <tr>
                    <th>Issue</th>
                    <th>State</th>
                    <th>Blocked by</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={entry <- @payload.blocked_auto}>
                    <td>
                      <div class="issue-stack">
                        <div class="issue-line">
                          <span class="issue-id"><%= entry.issue_identifier %></span>
                          <span :if={entry[:priority]} class="issue-pill issue-pill-priority">
                            <%= priority_label(entry[:priority]) %>
                          </span>
                        </div>
                        <span :if={entry[:title]} class="issue-title"><%= entry[:title] %></span>
                        <div :if={(entry[:labels] || []) != []} class="issue-meta">
                          <span :for={label <- entry[:labels] || []} class="issue-pill"><%= label %></span>
                        </div>
                        <div class="issue-links">
                          <a
                            :if={entry[:url]}
                            class="issue-link"
                            href={entry[:url]}
                            target="_blank"
                            rel="noreferrer"
                          >
                            Open in Linear
                          </a>
                        </div>
                      </div>
                    </td>
                    <td>
                      <span class={state_badge_class(entry.state)}>
                        <%= entry.state %>
                      </span>
                    </td>
                    <td>
                      <div class="detail-stack">
                        <span class="event-text"><%= entry.reason || "Blocked" %></span>
                        <span :if={(entry[:blocked_by] || []) != []} class="muted event-meta">
                          <%= blocker_list(entry[:blocked_by]) %>
                        </span>
                      </div>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% end %>
        </section>

        <section class="section-card">
          <div class="section-header">
            <div>
              <h2 class="section-title">Human waiting queue</h2>
              <p class="section-copy">Issues explicitly waiting on a person, offline step, or manual handoff.</p>
            </div>
          </div>

          <%= if @payload.human_waiting == [] do %>
            <p class="empty-state">No manual waiting issues are currently parked.</p>
          <% else %>
            <div class="table-wrap">
              <table class="data-table" style="min-width: 760px;">
                <thead>
                  <tr>
                    <th>Issue</th>
                    <th>State</th>
                    <th>Reason</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={entry <- @payload.human_waiting}>
                    <td>
                      <div class="issue-stack">
                        <div class="issue-line">
                          <span class="issue-id"><%= entry.issue_identifier %></span>
                          <span :if={entry[:priority]} class="issue-pill issue-pill-priority">
                            <%= priority_label(entry[:priority]) %>
                          </span>
                        </div>
                        <span :if={entry[:title]} class="issue-title"><%= entry[:title] %></span>
                        <div :if={(entry[:labels] || []) != []} class="issue-meta">
                          <span :for={label <- entry[:labels] || []} class="issue-pill"><%= label %></span>
                        </div>
                        <div class="issue-links">
                          <a
                            :if={entry[:url]}
                            class="issue-link"
                            href={entry[:url]}
                            target="_blank"
                            rel="noreferrer"
                          >
                            Open in Linear
                          </a>
                        </div>
                      </div>
                    </td>
                    <td>
                      <span class={state_badge_class(entry.state)}>
                        <%= entry.state %>
                      </span>
                    </td>
                    <td>
                      <span class="event-text"><%= entry.reason || "Waiting" %></span>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% end %>
        </section>
      <% end %>
    </section>
    """
  end

  defp load_payload do
    Presenter.state_payload(orchestrator(), snapshot_timeout_ms())
  end

  defp orchestrator do
    Endpoint.config(:orchestrator) || SymphonyElixir.Orchestrator
  end

  defp snapshot_timeout_ms do
    Endpoint.config(:snapshot_timeout_ms) || 15_000
  end

  defp completed_runtime_seconds(payload) do
    payload.codex_totals.seconds_running || 0
  end

  defp total_runtime_seconds(payload, now) do
    completed_runtime_seconds(payload) +
      Enum.reduce(payload.running, 0, fn entry, total ->
        total + runtime_seconds_from_started_at(entry.started_at, now)
      end)
  end

  defp format_runtime_and_turns(started_at, turn_count, now) when is_integer(turn_count) and turn_count > 0 do
    "#{format_runtime_seconds(runtime_seconds_from_started_at(started_at, now))} / #{turn_count}"
  end

  defp format_runtime_and_turns(started_at, _turn_count, now),
    do: format_runtime_seconds(runtime_seconds_from_started_at(started_at, now))

  defp format_runtime_seconds(seconds) when is_number(seconds) do
    whole_seconds = max(trunc(seconds), 0)
    mins = div(whole_seconds, 60)
    secs = rem(whole_seconds, 60)
    "#{mins}m #{secs}s"
  end

  defp runtime_seconds_from_started_at(%DateTime{} = started_at, %DateTime{} = now) do
    DateTime.diff(now, started_at, :second)
  end

  defp runtime_seconds_from_started_at(started_at, %DateTime{} = now) when is_binary(started_at) do
    case DateTime.from_iso8601(started_at) do
      {:ok, parsed, _offset} -> runtime_seconds_from_started_at(parsed, now)
      _ -> 0
    end
  end

  defp runtime_seconds_from_started_at(_started_at, _now), do: 0

  defp format_int(value) when is_integer(value) do
    value
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/.{3}(?=.)/, "\\0,")
    |> String.reverse()
  end

  defp format_int(_value), do: "n/a"

  defp state_badge_class(state) do
    base = "state-badge"
    normalized = state |> to_string() |> String.downcase()

    cond do
      String.contains?(normalized, ["progress", "running", "active"]) -> "#{base} state-badge-active"
      String.contains?(normalized, ["blocked", "error", "failed"]) -> "#{base} state-badge-danger"
      String.contains?(normalized, ["todo", "queued", "pending", "retry", "waiting", "review", "backlog"]) -> "#{base} state-badge-warning"
      true -> base
    end
  end

  defp schedule_runtime_tick do
    Process.send_after(self(), :runtime_tick, @runtime_tick_ms)
  end

  defp project_scope_label(project) when is_map(project) do
    if Map.get(project, :key), do: "Linear team", else: "Linear project"
  end

  defp project_scope_name(project) when is_map(project) do
    Map.get(project, :key) || Map.get(project, :slug) || "unknown"
  end

  defp project_url(project) when is_map(project), do: Map.get(project, :url)

  defp priority_label(priority) when is_integer(priority), do: "P#{priority}"
  defp priority_label(_priority), do: "Priority n/a"

  defp blocker_list(blocked_by) when is_list(blocked_by) do
    blocked_by
    |> Enum.map(&blocker_label/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
  end

  defp blocker_list(_blocked_by), do: ""

  defp blocker_label(%{} = blocker) do
    identifier = Map.get(blocker, :identifier) || Map.get(blocker, "identifier")
    state = Map.get(blocker, :state) || Map.get(blocker, "state")

    cond do
      present?(identifier) and present?(state) -> "#{identifier} (#{state})"
      present?(identifier) -> identifier
      present?(state) -> state
      true -> nil
    end
  end

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_value), do: false

  defp pretty_value(nil), do: "n/a"
  defp pretty_value(value), do: inspect(value, pretty: true, limit: :infinity)
end
