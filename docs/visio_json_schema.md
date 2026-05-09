# Visio JSON Schema

Visio diagrams are reconstructed from JSON specs in `05_visio_diagrams/json`.

## Top-Level Shape

```json
{
  "coordinate_system": {
    "visio_mapping": {
      "page_width_in": 8.0,
      "page_height_in": 5.0,
      "px_per_in": 96.0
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
```

## Supported Elements

| Type | Required fields | Notes |
| --- | --- | --- |
| `line` | `points`, `style` | Two points; supports arrows and dashed lines |
| `polyline` | `points`, `style` | Multiple connected segments |
| `circle_marker` | `center` or `position`, `radius_px`, `style` | Marker without text |
| `circle_text` | `center` or `position`, `radius_px`, `text_ascii`, `style` | Circle with centered text |
| `text` | `position`, `text_ascii`, `style` | Supports `rotation_deg`, `width_px`, `height_px` |

## Render Command

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_visio_diagrams.ps1 -DiagramId 3_61_1 -Force
```

Outputs:

```text
05_visio_diagrams/vsdx/<diagram_id>.vsdx
05_visio_diagrams/emf/<diagram_id>.emf
05_visio_diagrams/check_png/<diagram_id>_check.png
```
