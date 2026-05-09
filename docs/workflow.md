# Workflow

The repository is organized around reproducible transformations, not manual file hunting.

## Plot Figure Loop

1. Put original plot images in `01_origin_images`.
2. Run `scripts/extract_plot_data.py` to write CSV files into `02_extracted_data/csv_for_origin`.
3. Run `scripts/export_origin_figures.ps1`.
4. Inspect `04_figures_origin/png/*_final_emf_check.png`.
5. Use `04_figures_origin/emf/*_final.emf` in Word, PowerPoint, or Visio.

Project-specific renderers live at `scripts/render_<figure_id>_plot.ps1`. They are used before the generic renderer and should be created when a figure needs careful visual matching.

## Visio Diagram Loop

1. Put diagram source images in `visio`.
2. Store reconstruction specs in `05_visio_diagrams/json`.
3. Run `scripts/export_visio_diagrams.ps1`.
4. Inspect `05_visio_diagrams/check_png/*_check.png`.
5. Edit `05_visio_diagrams/vsdx/*.vsdx` manually if needed, and use `05_visio_diagrams/emf/*.emf` as final vector output.

## Reports

- Plot export report: `04_figures_origin/reports/export_report.csv`
- Visio export report: `05_visio_diagrams/exports/visio_export_report.csv`
- Optional plot comparison reports: `04_figures_origin/reports/*.csv`
- Figure asset registry: `06_notes/figure_registry.generated.csv`

## Practical Rules

- Keep source images, CSV data, JSON specs, and final checked outputs local; they are ignored by Git.
- Commit only the reusable method: scripts, docs, schemas, environment templates, and workflow instructions.
- Do not depend on absolute paths in committed scripts.
- Put one-off experiments in `05_visio_diagrams/exports` or a temporary branch.
- If a renderer becomes figure-specific, name it with the figure id so the batch exporter can discover it automatically.
