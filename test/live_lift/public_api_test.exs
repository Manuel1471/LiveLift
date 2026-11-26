defmodule LiveLift.PublicAPITest do
  use ExUnit.Case, async: true

  test "documented Elixir entry points keep their arities and kinds" do
    assert {:__using__, 1} in LiveLift.__info__(:macros)
    assert {:__using__, 1} in LiveLift.Client.__info__(:macros)
    assert {:client_template, 1} in LiveLift.Client.__info__(:macros)
    assert {:defclient, 2} in LiveLift.Client.__info__(:macros)
    assert {:island, 1} in LiveLift.View.__info__(:functions)
  end

  test "documented Mix tasks remain available by name" do
    for task <-
          ~w(live_lift.install live_lift.compile live_lift.audit live_lift.test live_lift.migrate) do
      module = Mix.Task.get(task)
      assert module && function_exported?(module, :run, 1), "missing Mix task #{task}"
    end
  end
end
