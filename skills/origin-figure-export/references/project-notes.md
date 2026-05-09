# Image_modification Figure Export Notes

Input directories:

- Source plot images: `01_origin_images\*.png`
- Extracted CSV files: `02_extracted_data\csv_for_origin\*.csv`

Output directories:

- EMF figures: `04_figures_origin\emf`
- Check PNG previews: `04_figures_origin\png`
- Reports: `04_figures_origin\reports`

Naming:

- `3_20.csv` -> `3_20_final.emf`
- `3_20.csv` -> `3_20_final_emf_check.png`

CSV formats used in this project:

- Extraction schema: `image_name,panel_id,curve_id,color_group,point_order,x,y,x_est,y_est,x_norm,y_norm_top0,y_norm_bottom0,x_pixel,y_pixel,...`
- Simple XY schema: first column is X and later columns are Y series.
- Template CSVs beginning with `_` should be skipped in batch export.

Project-specific renderer pattern:

- Put high-fidelity scripts at `scripts\render_<figure_id>_plot.ps1`.
- Support at least `-CsvPath`; prefer `-EmfPath` and `-PngPath`.
- If a script only supports `-OutputPath`, the batch renderer calls it once for `.emf` and once for `.png`.

Known special case:

- `3_20.csv` only captured the upper portion of red and blue curves. `scripts\render_3_20_plot.ps1` uses the CSV for panel and axis calibration and recovers full red/blue curve geometry from `01_origin_images\3_20.png`.
