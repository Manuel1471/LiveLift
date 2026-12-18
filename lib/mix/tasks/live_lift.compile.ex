defmodule Mix.Tasks.LiveLift.Compile do
  @moduledoc """
  Generates the browser registry and matching runtime for the current app.
  Add `--check` to compare existing generated files instead of writing them.
  Use the same generator options and Mix environment in both steps.

      mix live_lift.compile --output assets/js/generated_views.js
      mix live_lift.compile --output assets/js/generated_views.js --check

  Split mode checks every active chunk and source map. Copied runtimes and
  declarations are checked as well; `--npm-runtime` leaves npm resolution to
  the bundler. See the versioned-assets guide for CI use and limitations.
  """
  use Mix.Task

  alias LiveLift.Client.Assets

  @shortdoc "Compiles LiveLift views and checks the browser runtime during bundling"

  @impl Mix.Task
  def run(args) do
    {opts, modules, invalid} =
      OptionParser.parse(args,
        strict: [
          output: :string,
          runtime_output: :string,
          npm_runtime: :boolean,
          split: :boolean,
          check: :boolean
        ]
      )

    unless invalid == [] and modules == [] and is_binary(opts[:output]) and
             not (opts[:npm_runtime] == true and is_binary(opts[:runtime_output])) do
      Mix.raise(
        "usage: mix live_lift.compile --output assets/js/generated_views.js [--runtime-output assets/js/live_lift_runtime.js | --npm-runtime] [--split] [--check]"
      )
    end

    Mix.Task.run("compile")

    app = Mix.Project.config()[:app]

    case Application.load(app) do
      :ok -> :ok
      {:error, {:already_loaded, ^app}} -> :ok
    end

    view_modules =
      app
      |> Application.spec(:modules)
      |> Enum.filter(fn module ->
        Code.ensure_loaded?(module) and
          function_exported?(module, :__live_lift_client_template__, 0) and
          is_list(module.__live_lift_client_template__())
      end)

    output = Path.expand(opts[:output])

    {specifier, binding, runtime} = Assets.runtime(output, opts)
    link = Assets.link(specifier, binding)

    files =
      if opts[:split] do
        split_registry_files(view_modules, output, link, runtime)
      else
        registry_files(view_modules, output, link)
      end

    files =
      Stream.concat(files, [
        Assets.registry_types(output, specifier) | Assets.runtime_files(runtime, binding)
      ])

    if opts[:check] do
      verify!(files)
      Mix.shell().info("Verified #{Path.relative_to_cwd(output)} (#{length(view_modules)} views)")
    else
      if opts[:split], do: File.mkdir_p!(Path.rootname(output) <> "_views")

      Enum.each(files, fn {path, data} ->
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, data)
      end)

      if runtime, do: Mix.shell().info("Copied #{Path.relative_to_cwd(elem(runtime, 0))}")

      Mix.shell().info(
        "Generated #{Path.relative_to_cwd(output)} (#{length(view_modules)} views)"
      )
    end
  end

  # Verify the very same artifact stream that generation consumes. Only active
  # outputs are in scope: retaining digested assets from previous rollouts is
  # a valid consumer policy, so never delete or reject unrelated files.
  defp verify!(files) do
    failures =
      Enum.flat_map(files, fn {path, data} ->
        case compare(path, data) do
          :ok -> []
          :stale -> [{path, "stale"}]
          :non_regular -> [{path, "unreadable (not a regular file)"}]
          {:error, :enoent} -> [{path, "missing"}]
          {:error, reason} -> [{path, "unreadable (#{:file.format_error(reason)})"}]
        end
      end)

    if failures != [] do
      details =
        failures
        |> Enum.sort()
        |> Enum.map_join("\n", fn {path, reason} ->
          "  #{reason}: #{Path.relative_to_cwd(path)}"
        end)

      Mix.raise(
        "LiveLift generated asset check failed:\n#{details}\nRegenerate with the same options without --check. No generated assets were written."
      )
    end
  end

  defp compare(path, data) do
    # Never open special files and avoid loading oversized stale artifacts.
    with {:ok, %File.Stat{type: :regular, size: size}} <- File.stat(path),
         true <- size == :erlang.iolist_size(data),
         {:ok, actual} <- File.read(path) do
      if actual == IO.iodata_to_binary(data), do: :ok, else: :stale
    else
      {:ok, %File.Stat{}} -> :non_regular
      {:error, _} = error -> error
      false -> :stale
    end
  end

  defp registry_files(modules, output, link) do
    {registry, source_map} = LiveLift.Client.Compiler.compile_registry_with_map(modules, output)

    [
      {output, [registry, link, "//# sourceMappingURL=#{Path.basename(output)}.map\n"]},
      {output <> ".map", source_map}
    ]
  end

  defp split_registry_files(modules, output, link, runtime) do
    directory = Path.rootname(output) <> "_views"
    relative_directory = Path.basename(directory)

    # Keep memory bounded to a single compiled island while checking or writing.
    chunks =
      modules
      |> Enum.reject(&function_exported?(&1, :__live_lift_component__, 0))
      |> Enum.sort()
      |> Enum.map(fn module ->
        name = Atom.to_string(module) |> String.replace_prefix("Elixir.", "")
        filename = URI.encode(name, &URI.char_unreserved?/1) <> ".js"
        {module, name, filename}
      end)

    if runtime do
      {destination, _source} = runtime

      if Enum.any?(chunks, fn {_, _, filename} ->
           path = Path.join(directory, filename)
           destination == path or destination == path <> ".map"
         end) do
        Mix.raise("split view chunks and runtime output must use different paths")
      end
    end

    entries =
      Enum.map_join(chunks, ",\n", fn {_, name, filename} ->
        import_path = Jason.encode!("./#{relative_directory}/#{filename}")
        "  [#{Jason.encode!(name)}]: () => import(#{import_path})"
      end)

    registry =
      "// Generated by LiveLift. Do not edit.\nexport const views = {\n" <>
        entries <> "\n};\n" <> link

    chunks
    |> Stream.flat_map(fn {module, _, filename} ->
      registry_files([module], Path.join(directory, filename), "")
    end)
    |> Stream.concat([{output, registry}])
  end
end
