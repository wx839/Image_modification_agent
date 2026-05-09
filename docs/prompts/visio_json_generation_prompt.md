# Visio JSON Generation Prompt

Use this prompt when asking an AI model to analyze a diagram source image and produce a reconstruction spec for `scripts/render_visio_from_json.ps1`.

```text
Analyze the provided diagram image and return a JSON specification that can be rendered by this repository's Visio JSON renderer.

Use this top-level structure:

{
  "coordinate_system": {
    "visio_mapping": {
      "page_width_in": <number>,
      "page_height_in": <number>,
      "px_per_in": <number>
    }
  },
  "style_defaults": {
    "stroke": "#202020",
    "stroke_width_pt": 1.6,
    "fill": "none",
    "font_family": "Times New Roman",
    "font_size_pt": 14
  },
  "elements": []
}

Use image pixel coordinates for element points and positions. Prefer text_ascii for labels. Supported element types are line, polyline, circle_marker, circle_text, and text.
```
