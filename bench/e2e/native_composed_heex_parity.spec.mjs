import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {expect, test} from "@playwright/test";

const repo = fileURLToPath(new URL("../../", import.meta.url));
const hookSource = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url), "utf8");

test("composed native HEEx matches Phoenix SSR before and after a local event", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    defmodule NativeComposedHEExSSR do
      use Phoenix.Component

      attr :title, :string, required: true
      attr :selected, :boolean, default: false
      slot :inner_block, required: true

      def card(assigns) do
        ~H"""
        <article class={["card", @selected && "selected"]} title={@title}>
          <h2>{@title}</h2>{render_slot(@inner_block)}
        </article>
        """
      end

      def render(assigns) do
        ~H"""
        <section :if={@visible}>
          <div :for={item <- @items} :key={item.id} id={item.id}>
            <.card title={item.profile.name} selected={item.selected}>
              <p class="note">{item.profile.note}</p>
              <button phx-click="select" phx-value-id={item.id}>{item.profile.name}</button>
            </.card>
          </div>
        </section>
        """
      end
    end

    source = ~S"""
    <section :if={@visible}>
      <div :for={item <- @items} :key={item.id} id={item.id}>
        <.card title={item.profile.name} selected={item.selected}>
          <p class="note">{item.profile.note}</p>
          <button phx-click="select" phx-value-id={item.id}>{item.profile.name}</button>
        </.card>
      </div>
    </section>
    """
    components = %{
      "card" => %{
        file: "native_composed_heex.ex",
        line: 1,
        source: ~S"""
          <article class={["card", @selected && "selected"]} title={@title}><h2>{@title}</h2>{render_slot(@inner_block)}</article>
          """
      }
    }
    tree = Template.compile_liveview(source, "native_composed_heex.ex", ["select"], components)
    state = %{
      visible: true,
      items: [
        %{id: "row-a", visible: true, selected: false, profile: %{name: "Ada", note: "Original note"}},
        %{id: "row-b", visible: true, selected: false, profile: %{name: "Lin", note: "Second note"}}
      ]
    }
    updated = %{state |
      items: Enum.map(state.items, fn
        %{id: "row-a", profile: profile} = item ->
          %{item | profile: %{profile | note: "Updated note"}}
        item -> item
      end)
    }
    render = fn value ->
      value
      |> NativeComposedHEExSSR.render()
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()
    end
    IO.puts(Jason.encode!(%{
      tree: tree,
      state: state,
      initial_html: render.(state),
      updated_html: render.(updated)
    }))
  `;
  const fixture = JSON.parse(execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", probe], {
    cwd: repo,
    encoding: "utf8",
  }).trim());

  const actual = await page.evaluate(async ({source, tree, state, initialHtml}) => {
    const url = URL.createObjectURL(new Blob([source], {type: "text/javascript"}));
    try {
      const {createClientHook} = await import(url);
      const root = document.createElement("main");
      root.dataset.liveLiftModule = "Composed";
      root.dataset.liveLiftMode = "component";
      root.dataset.liveLiftState = JSON.stringify(state);
      root.innerHTML = initialHtml;
      document.body.append(root);

      const sent = [];
      const hook = {
        ...createClientHook({Composed: {
          template: tree,
          actions: {
            select(current, event) {
              return {
                ...current,
                items: current.items.map((item) => item.id === event.params.id
                  ? {...item, profile: {...item.profile, note: "Updated note"}}
                  : item),
              };
            },
          },
        }}),
        el: root,
        pushEventTo: (_target, _event, payload) => sent.push(payload),
      };
      hook.mounted();

      const snapshot = () => [...root.querySelectorAll("section > div")].map((row) => {
        const card = row.querySelector("article");
        const button = card.querySelector("button");
        return {
          id: row.id,
          className: card.className,
          title: card.getAttribute("title"),
          heading: card.querySelector("h2").textContent,
          note: card.querySelector(".note").textContent,
          buttonText: button.textContent,
          buttonEvent: button.getAttribute("phx-click"),
          buttonParam: button.getAttribute("phx-value-id"),
        };
      });

      const before = snapshot();
      const rowA = root.querySelector("#row-a");
      const rowB = root.querySelector("#row-b");
      const buttonB = rowB.querySelector("button");
      buttonB.focus();
      const focusedRowBBefore = document.activeElement === buttonB;
      root.querySelector('#row-a button[phx-click="select"]').dispatchEvent(
        new MouseEvent("click", {bubbles: true, cancelable: true}),
      );
      const after = snapshot();
      const result = {
        before,
        after,
        state: hook.state,
        sent,
        identity: {
          rowA: root.querySelector("#row-a") === rowA,
          rowB: root.querySelector("#row-b") === rowB,
          focusedRowBBefore,
          focusedRowBAfter: document.activeElement === buttonB,
        },
      };
      hook.destroyed();
      root.remove();
      return result;
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, tree: fixture.tree, state: fixture.state, initialHtml: fixture.initial_html});

  const expected = await page.evaluate(({initialHtml, updatedHtml}) => {
    const read = (html) => {
      const root = document.createElement("main");
      root.innerHTML = html;
      return [...root.querySelectorAll("section > div")].map((row) => {
        const card = row.querySelector("article");
        const button = card.querySelector("button");
        return {
          id: row.id,
          className: card.className,
          title: card.getAttribute("title"),
          heading: card.querySelector("h2").textContent,
          note: card.querySelector(".note").textContent,
          buttonText: button.textContent,
          buttonEvent: button.getAttribute("phx-click"),
          buttonParam: button.getAttribute("phx-value-id"),
        };
      });
    };
    return {before: read(initialHtml), after: read(updatedHtml)};
  }, {initialHtml: fixture.initial_html, updatedHtml: fixture.updated_html});

  expect(actual.before).toEqual(expected.before);
  expect(actual.after).toEqual(expected.after);
  expect(actual.before.map(({id}) => id)).toEqual(["row-a", "row-b"]);
  expect(actual.after.map(({id}) => id)).toEqual(["row-a", "row-b"]);
  expect(actual.identity).toEqual({
    rowA: true,
    rowB: true,
    focusedRowBBefore: true,
    focusedRowBAfter: true,
  });
  expect(actual.sent).toEqual([{id: "row-a", _live_lift_seq: 1}]);
  expect(actual.state.items[0].profile.note).toBe("Updated note");
});
