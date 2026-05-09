# Image Modification

This repository rebuilds research figures from user-provided source images into editable or publication-ready outputs. It is published as a method-only workflow: the repository does not track project-specific source images, extracted data, reconstruction specs, or exported figure files.

| Loop | Input | Intermediate | Output |
| --- | --- | --- | --- |
| Plot figures | `01_origin_images/*.png` | `02_extracted_data/csv_for_origin/*.csv` | `04_figures_origin/emf/*.emf` and `04_figures_origin/png/*_check.png` |
| Visio diagrams | `visio/*.png` and `05_visio_diagrams/json/*.json` | `05_visio_diagrams/vsdx/*.vsdx` | `05_visio_diagrams/emf/*.emf` and `05_visio_diagrams/check_png/*_check.png` |

The project is designed so a fresh clone can create the working folders, accept a user's own inputs, and regenerate outputs through project scripts without depending on user-specific absolute paths.

## Quick Start

Run from PowerShell at the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -InstallPythonDeps
```

Put your own plot source images in `01_origin_images`. If you also rebuild diagrams, put diagram source images in `visio` and JSON reconstruction specs in `05_visio_diagrams/json`.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_all.ps1 -Force
```

For a faster render-only pass that keeps existing CSV data:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_all.ps1 -SkipExtract -Force
```

Render selected plot figures:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -FigureId 3_20,3_21 -Force
```

Render selected Visio diagrams:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_visio_diagrams.ps1 -DiagramId 3_61_1,4_47 -Force
```

## Requirements

- Windows PowerShell
- Python 3.10+
- Python packages in `requirements.txt`
- Microsoft Visio for the Visio JSON -> VSDX/EMF loop
- Optional: OriginLab and MCP adapters in `originlab-mcp/` and `Office-Visio-MCP-Server/` for AI-assisted manual workflows

The current plot EMF exporter uses Windows `System.Drawing`; it does not require Origin to batch-render the existing CSV files.

## Repository Layout

```text
01_origin_images/                 Source plot images
02_extracted_data/csv_for_origin/  Extracted CSV data for plot rendering
02_extracted_data/digitized_from_plots/
04_figures_origin/emf/             Final plot EMF exports
04_figures_origin/png/             Plot check PNG previews
04_figures_origin/reports/         Export and quality reports
05_visio_diagrams/json/            Diagram reconstruction specs
05_visio_diagrams/vsdx/            Editable Visio outputs
05_visio_diagrams/emf/             Visio EMF exports
05_visio_diagrams/check_png/       Visio check PNG previews
06_notes/                          Figure registry and project notes
scripts/                           Reproducible project entry points
skills/origin-figure-export/       Codex skill packaged with the repo
docs/                              Workflow and schema notes
environment/                       Local config templates
originlab-mcp/                     Optional OriginLab MCP adapter
Office-Visio-MCP-Server/           Optional Visio MCP adapter
```

## Main Commands

Extract plot data:

```powershell
python .\scripts\extract_plot_data.py --source-dir .\01_origin_images --csv-dir .\02_extracted_data\csv_for_origin --no-ocr
```

Batch export plot figures:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -All -Force
```

Batch export Visio diagrams:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_visio_diagrams.ps1 -Force
```

Verify plot previews against source images:

```powershell
python .\scripts\compare_emf_check.py 3_20 3_21 --csv-out .\04_figures_origin\reports\quality_check.csv
```

## Codex Skill

The reusable skill is stored in `skills/origin-figure-export`. It is versioned with this repository so a future clone keeps the AI workflow instructions.

To install it into the local Codex skill directory:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -InstallSkill
```

## GitHub Notes

This repository intentionally tracks only the method: scripts, docs, schemas, environment templates, and reusable workflow instructions. User-specific files are local artifacts and are ignored by Git:

- Source plot images: `01_origin_images/*`
- Source diagram images: `visio/*`
- Extracted plot CSV files: `02_extracted_data/csv_for_origin/*`
- Visio reconstruction JSON specs: `05_visio_diagrams/json/*`
- Generated EMF, PNG, VSDX, reports, and comparison files under `04_figures_origin` and `05_visio_diagrams`

Keep local virtual environments and generated `.codex/config.json` out of git; they are also ignored by `.gitignore`.
