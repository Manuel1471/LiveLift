// HTML parsers restore these SVG names after tokenizing them in lowercase.
const __liveLiftSvgTags = __liveLiftSvgNames(`
  altGlyph altGlyphDef altGlyphItem clipPath feBlend feColorMatrix
  feComponentTransfer feComposite feConvolveMatrix feDiffuseLighting
  feDisplacementMap feDistantLight feDropShadow feFlood feFuncA feFuncB
  feFuncG feFuncR feGaussianBlur feImage feMerge feMergeNode feMorphology
  feOffset fePointLight feSpecularLighting feSpotLight feTile feTurbulence
  glyphRef linearGradient radialGradient textPath
`);
const __liveLiftSvgAttrs = __liveLiftSvgNames(`
  attributeName attributeType baseFrequency baseProfile calcMode clipPathUnits
  diffuseConstant edgeMode filterUnits glyphRef gradientTransform gradientUnits
  kernelMatrix kernelUnitLength keyPoints keySplines keyTimes lengthAdjust
  limitingConeAngle markerHeight markerUnits markerWidth maskContentUnits
  maskUnits numOctaves pathLength patternContentUnits patternTransform patternUnits
  pointsAtX pointsAtY pointsAtZ preserveAlpha preserveAspectRatio primitiveUnits
  refX refY repeatCount repeatDur requiredExtensions requiredFeatures
  specularConstant specularExponent spreadMethod startOffset stdDeviation
  stitchTiles surfaceScale systemLanguage tableValues targetX targetY textLength
  viewBox viewTarget xChannelSelector yChannelSelector zoomAndPan
`);
const __liveLiftSvgAttrNamespaces = new Map([
  ...["actuate", "arcrole", "href", "role", "show", "title", "type"].map(
    (name) => [`xlink:${name}`, "http://www.w3.org/1999/xlink"]
  ),
  ["xml:lang", "http://www.w3.org/XML/1998/namespace"],
  ["xml:space", "http://www.w3.org/XML/1998/namespace"],
  ["xmlns", "http://www.w3.org/2000/xmlns/"],
  ["xmlns:xlink", "http://www.w3.org/2000/xmlns/"],
]);

function __liveLiftSvgNames(names) {
  return new Map(names.trim().split(/\s+/).map((name) => [name.toLowerCase(), name]));
}

function __liveLiftPrepareSvg(nodes, inSvg = false) {
  for (const node of nodes) {
    if (node.type !== "element") continue;
    const tag = node.tag.toLowerCase();
    const svg = inSvg || tag === "svg";
    if (svg) {
      const name = __liveLiftSvgTags.get(tag) ?? tag;
      node.name = name;
      node.create = () => document.createElementNS("http://www.w3.org/2000/svg", name);
      const namespaced = [];
      for (const attr of node.attrs) {
        const lower = attr.name.toLowerCase();
        attr.name = __liveLiftSvgAttrs.get(lower) ?? lower;
        const namespace = __liveLiftSvgAttrNamespaces.get(attr.name);
        if (namespace) namespaced.push([namespace, attr.name]);
      }
      if (namespaced.length) {
        const formatText = node.format;
        node.format = (element) => {
          formatText?.(element);
          for (const [namespace, attribute] of namespaced) {
            const value = element.getAttribute(attribute);
            if (value === null) continue;
            element.removeAttribute(attribute);
            element.setAttributeNS(namespace, attribute, value);
          }
        };
      }
    }
    // Children of SVG title and desc are parsed as HTML content.
    __liveLiftPrepareSvg(node.children, svg && tag !== "title" && tag !== "desc");
  }
  return nodes;
}
