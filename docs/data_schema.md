# Plot Data Schema

`02_extracted_data/csv_for_origin` supports two CSV styles.

## Extraction CSV

This is produced by `scripts/extract_plot_data.py`.

Required columns used by the batch renderer:

| Column | Meaning |
| --- | --- |
| `image_name` | Source image filename |
| `panel_id` | Panel number for multi-panel figures |
| `curve_id` | Curve identifier within a panel |
| `color_group` | Color hint such as `red`, `blue`, `black`, `green` |
| `point_order` | Draw order along the curve |
| `x` | Estimated data X value |
| `y` | Estimated data Y value |
| `x_pixel` | Source image X pixel |
| `y_pixel` | Source image Y pixel |

Additional calibration columns may be present and should be preserved.

## Simple XY CSV

The first column is X. Later columns are Y series.

```csv
x_kPa,depth_cm
0,0
1,2.4
2,4.8
```

Error columns can be included, but the generic renderer skips columns with names containing `err`.

## Naming

Use the figure id as the filename:

```text
3_20.csv
4_60_a.csv
```

The exporter writes:

```text
04_figures_origin/emf/<figure_id>_final.emf
04_figures_origin/png/<figure_id>_final_emf_check.png
```
