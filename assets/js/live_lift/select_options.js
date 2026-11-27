function __liveLiftPrepareSelects(nodes) {
  for (const node of nodes) {
    if (node.type !== "element") continue;
    if (node.tag.toLowerCase() === "select" && !node.create) {
      node.format = (element) => {
        element.__liveLiftAfterPatch = __liveLiftSelectDefaults;
      };
    }
    __liveLiftPrepareSelects(node.children);
  }
  return nodes;
}

function __liveLiftSelectDefaults(select) {
  if (select.multiple) return;
  const options = select.options;
  let firstEnabled = -1;
  let lastSelected = -1;
  const useFallback = select.size <= 1;
  for (let index = 0; index < options.length; index++) {
    const option = options[index];
    if (option.defaultSelected) lastSelected = index;
    if (useFallback && firstEnabled < 0 && !option.matches(":disabled")) firstEnabled = index;
  }
  const index = lastSelected < 0 ? firstEnabled : lastSelected;
  if (select.selectedIndex !== index) select.selectedIndex = index;
}
