---
name: origin-figure-export
description: Batch render extracted plot CSV files in this Image_modification repository into EMF figures and matching PNG previews. Use when Codex needs to run the project figure export loop, regenerate one or more csv_for_origin figures, create project-specific renderers, or verify Origin-style EMF outputs.
---

# Origin Figure Export

Use this skill inside an `Image_modification` clone when turning extracted plot CSV files into final `.emf` figures plus matching `_final_emf_check.png` previews.

## Fast Path

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -All -Force
```

For selected figures:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -FigureId 3_20 -Force
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -FigureId 3_20,3_21,3_24 -Force
```

Outputs:

- `04_figures_origin\emf\<figure_id>_final.emf`
- `04_figures_origin\png\<figure_id>_final_emf_check.png`
- `04_figures_origin\reports\export_report.csv`

## Workflow

1. Confirm the CSV exists in `02_extracted_data\csv_for_origin` and the source image exists in `01_origin_images`.
2. Prefer a project renderer named `scripts\render_<figure_id>_plot.ps1` when present. These scripts preserve tuned layouts such as `3_19` and `3_20`.
3. Otherwise use the generic renderer in `scripts\export_origin_figures.ps1`. It supports extraction CSVs with `curve_id/color_group/x/y/x_pixel/y_pixel` and simple wide XY CSVs.
4. Inspect the generated PNG preview before accepting the EMF.
5. Do not edit source CSV data unless explicitly requested. If a CSV is incomplete but the source image has the visible curve, recover curve geometry in a figure-specific renderer.

## Notes

Read `references/project-notes.md` before changing output naming or creating new figure-specific renderers.

Use the project script as the source of truth. The bundled `scripts\export-origin-figures.ps1` wrapper only delegates to the repository script when the skill is installed outside the repo.
