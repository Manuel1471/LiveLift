function __liveLiftPrepareText(nodes, inSvg = false) {
  for (const node of nodes) {
    if (node.type !== "element") continue;
    const tag = node.tag.toLowerCase();
    const svg = inSvg || tag === "svg";
    const preformatted = tag === "pre" || tag === "textarea";
    if ((preformatted || svg) &&
        node.children.some((child) => child.type === "binding") &&
        node.children.every((child) => ["text", "binding", "element"].includes(child.type))) {
      node.format = (element) => __liveLiftNormalizeText(element, node.children, tag === "textarea", preformatted);
    }
    __liveLiftPrepareText(node.children, svg && tag !== "title" && tag !== "desc");
  }
  return nodes;
}

function __liveLiftNormalizeText(element, children, textarea, leading) {
  let cursor = element.firstChild;
  let previousCR = false;
  for (const child of children) {
    if (child.type === "element") {
      // A conditional may emit no elements, and a keyed loop may emit several.
      while (cursor && (cursor.nodeType === 1 || cursor.__liveLiftReuse)) {
        cursor = cursor.nextSibling;
        leading = false;
        previousCR = false;
      }
      continue;
    }

    // Outside textarea a binding is surrounded by two synthetic comments.
    const binding = child.type === "binding";
    const marked = binding && !textarea;
    const text = marked ? cursor.nextSibling : cursor;
    const source = binding ? text.data : (child.html_line_break ?? "") + child.value;
    let value = binding ? source.replace(/\r\n?/g, "\n") : text.data;

    if (previousCR && source.startsWith("\n")) value = value.slice(1);
    if (source) previousCR = source.endsWith("\r");
    if (child.html_line_break || (!textarea && source.startsWith("<!--"))) leading = false;
    if (leading && value) {
      if (value.startsWith("\n")) value = value.slice(1);
      leading = false;
    }
    if (text.data !== value) text.data = value;
    cursor = marked ? text.nextSibling.nextSibling : text.nextSibling;
  }
}
