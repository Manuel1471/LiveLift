defmodule LiveLift.CompileTaskTest do
  use ExUnit.Case, async: false

  test "generates a view registry and copies the browser runtime" do
    directory =
      Path.join(System.tmp_dir!(), "live_lift_compile_#{System.unique_integer([:positive])}")

    output = Path.join(directory, "generated_views.js")

    on_exit(fn -> File.rm_rf!(directory) end)
    Mix.Tasks.LiveLift.Compile.run(["--output", output])

    assert File.read!(output) =~ "export const views = {"

    assert File.read!(Path.join(directory, "live_lift_runtime.js")) =~
             "export function createClientHook"

    assert File.read!(Path.join(directory, "generated_views.d.ts")) =~
             ~s(from "./live_lift_runtime.js")

    assert File.read!(Path.join(directory, "live_lift_runtime.d.ts")) =~
             "export declare function createClientHook"
  end

  test "copied registries reject an incompatible runtime before loading views" do
    directory =
      Path.join(System.tmp_dir!(), "live_lift_compat_#{System.unique_integer([:positive])}")

    output = Path.join(directory, "app/generated_views.mjs")
    runtime = Path.join(directory, "runtime/client.mjs")

    on_exit(fn -> File.rm_rf!(directory) end)

    Mix.Tasks.LiveLift.Compile.run(["--output", output, "--runtime-output", runtime])

    assert File.read!(output) =~ ~s(from "../runtime/client.mjs")
    assert File.read!(Path.rootname(output) <> ".d.mts") =~ ~s(from "../runtime/client.mjs")
    assert File.exists?(Path.rootname(runtime) <> ".d.mts")

    command = ["--input-type=module", "-e", "await import(process.argv[1])", output]
    assert {_, 0} = System.cmd("node", command, stderr_to_stdout: true)

    source = File.read!(runtime)
    File.write!(runtime, String.replace(source, "__liveLiftRuntime_", "__differentRuntime_"))

    assert {error, 1} = System.cmd("node", command, stderr_to_stdout: true)
    assert error =~ "does not provide an export named '__liveLiftRuntime_"
  end

  test "check lists all failures without modifying or repairing generated assets" do
    root = asset_dir()
    output = Path.join(root, "assets/views.js")
    runtime = Path.join(root, "runtime/custom.js")
    args = ["--output", output, "--runtime-output", runtime]
    check = args ++ ["--check"]

    assert_raise Mix.Error, ~r/missing: .*views.js/, fn ->
      Mix.Tasks.LiveLift.Compile.run(check)
    end

    refute File.exists?(Path.dirname(output))
    refute File.exists?(Path.dirname(runtime))

    Mix.Tasks.LiveLift.Compile.run(args)
    File.touch!(output, {{2020, 1, 1}, {0, 0, 0}})
    before = File.stat!(output).mtime
    Mix.Tasks.LiveLift.Compile.run(check)
    assert File.stat!(output).mtime == before

    types = Path.join(root, "runtime/custom.d.ts")
    File.rm!(types)
    File.write!(runtime, "x")
    # A same-length change must not pass a size-only check.
    <<first, rest::binary>> = File.read!(output)
    wrong = <<Bitwise.bxor(first, 1), rest::binary>>
    File.write!(output, wrong)
    File.rm!(output <> ".map")
    File.mkdir!(output <> ".map")

    error = assert_raise Mix.Error, fn -> Mix.Tasks.LiveLift.Compile.run(check) end
    assert error.message =~ "stale: #{Path.relative_to_cwd(output)}"
    assert error.message =~ "stale: #{Path.relative_to_cwd(runtime)}"
    assert error.message =~ "missing: #{Path.relative_to_cwd(types)}"
    assert error.message =~ "unreadable"
    assert File.read!(output) == wrong
    assert File.read!(runtime) == "x"
    refute File.exists?(types)
  end

  test "check respects npm and split selections and leaves unrelated files untouched" do
    root = asset_dir()
    output = Path.join(root, "generated.mjs")
    args = ["--split", "--npm-runtime", "--output", output]
    Mix.Tasks.LiveLift.Compile.run(args)
    other = Path.join(root, "previous-release.js")
    File.write!(other, "retain")
    Mix.Tasks.LiveLift.Compile.run(args ++ ["--check"])
    assert File.read!(other) == "retain"
    assert File.read!(Path.join(root, "generated.d.mts")) =~ "live-lift-assets"
    refute File.exists?(Path.join(root, "live_lift_runtime.js"))
    refute File.exists?(output <> ".map")

    assert_raise Mix.Error, ~r/stale/, fn ->
      Mix.Tasks.LiveLift.Compile.run(["--output", output, "--check"])
    end

    refute File.exists?(output <> ".map")
  end

  test "npm runtime is exclusive with writing a copied runtime" do
    assert_raise Mix.Error, ~r/--runtime-output.*--npm-runtime/, fn ->
      Mix.Tasks.LiveLift.Compile.run([
        "--output",
        "unused.js",
        "--runtime-output",
        "unused_runtime.js",
        "--npm-runtime"
      ])
    end
  end

  defp asset_dir do
    root = Path.join(System.tmp_dir!(), "live_lift_asset_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    root
  end
end
