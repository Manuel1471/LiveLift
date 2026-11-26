function __liveLiftPrepareTables(nodes) {
  for (const node of nodes) {
    if (node.type !== "element") continue;
    if (node.tag === "table" && node.children.some((child) => child.tag === "tr")) {
      node.format = __liveLiftInsertTableBody;
    }
    __liveLiftPrepareTables(node.children);
  }
  return nodes;
}

function __liveLiftInsertTableBody(table) {
  let body;
  for (const child of [...table.childNodes]) {
    // A reused keyed row is represented by a placeholder until reconciliation.
    const tag = (child.__liveLiftReuse ?? child).localName;
    if (tag === "tr") {
      if (!body) {
        body = table.ownerDocument.createElement("tbody");
        table.insertBefore(body, child);
      }
      body.append(child);
    } else if (tag) {
      body = undefined;
    } else if (body) {
      body.append(child);
    }
  }
}
