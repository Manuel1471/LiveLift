defmodule LiveLift.Rollout do
  @moduledoc """
  Sticky, server-selected canaries for opted-in views and components.

  Configure `:rollout` as a map from module to whole percentage (0–100).
  With a map, unlisted modules and invalid/missing cohort keys stay on Phoenix.
  Without this setting, existing opt-ins behave as before. Provide an opaque,
  server-issued session token in the `:live_lift_cohort` assign. Never use a
  customer identifier. The decision is pinned for the mounted instance; the
  existing emergency switches always apply immediately on the next server
  interaction. No cookies, external services or browser flags are required.
  """

  @decision :__live_lift_rollout_admitted
  @type reason ::
          :unmanaged
          | :canary
          | :control
          | :unlisted
          | :missing_cohort
          | :invalid_policy
          | :disabled

  @doc """
  Preview eligibility for a **fresh mount** with this server-supplied token.
  This does not emit telemetry or alter a live connection. Global and
  per-component emergency switches take precedence over every rollout.
  """
  @spec preview(module(), term()) :: reason()
  def preview(module, cohort) when is_atom(module) do
    if LiveLift.Component.enabled?(module), do: decide(module, cohort), else: :disabled
  end

  @doc false
  def admit(%{assigns: %{@decision => _}} = socket, _module, _incoming), do: socket

  def admit(socket, module, incoming) do
    key = Map.get(incoming, :live_lift_cohort, Map.get(socket.assigns, :live_lift_cohort))
    decision = decide(module, key)

    if decision != :unmanaged do
      reason = if LiveLift.Component.enabled?(module), do: decision, else: :disabled

      :telemetry.execute(
        [:live_lift, :rollout, :admission],
        %{count: 1},
        %{
          component: module,
          reason: reason,
          mode: if(reason == :canary, do: :client, else: :server),
          phase: if(Phoenix.LiveView.connected?(socket), do: :connected, else: :static)
        }
      )
    end

    Phoenix.Component.assign(socket, @decision, decision in [:unmanaged, :canary])
  end

  @doc false
  def admitted?(%{@decision => admitted}, _module), do: admitted == true

  # Also support direct component rendering before the standard mount/update.
  def admitted?(assigns, module),
    do: decide(module, Map.get(assigns, :live_lift_cohort)) in [:unmanaged, :canary]

  defp decide(module, key) do
    case Application.fetch_env(:live_lift, :rollout) do
      :error -> :unmanaged
      {:ok, policy} when is_map(policy) -> select(Map.fetch(policy, module), module, key)
      {:ok, _} -> :invalid_policy
    end
  end

  defp select(:error, _module, _key), do: :unlisted
  defp select({:ok, 0}, _module, _key), do: :control

  defp select({:ok, percent}, module, key) when is_integer(percent) and percent in 1..100 do
    cond do
      not (is_binary(key) and byte_size(key) in 1..128) -> :missing_cohort
      percent == 100 -> :canary
      bucket(module, key) < percent -> :canary
      true -> :control
    end
  end

  defp select(_, _, _), do: :invalid_policy

  # Stable across BEAM releases/nodes and rollout percentage changes.
  defp bucket(module, key) do
    <<sample::unsigned-big-32, _::binary>> =
      :crypto.hash(:sha256, ["live_lift/rollout/v1", 0, Atom.to_string(module), 0, key])

    div(sample * 100, 4_294_967_296)
  end
end
