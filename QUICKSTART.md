# Quickstart

## 1. Prepare the workspace

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -InstallPythonDeps
```

This creates missing project folders, installs Python dependencies, and writes a local `.codex/config.json` if one does not already exist.

## 2. Add local inputs

Add your own files locally:

- Plot source images: `01_origin_images`
- Diagram source images: `visio`
- Diagram JSON specs: `05_visio_diagrams/json`

These inputs, generated CSV files, JSON specs, EMF files, PNG previews, VSDX files, and reports are ignored by Git so the public repository stays method-only.

## 3. Rebuild the complete loop

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_all.ps1 -Force
```

This runs:

1. `01_origin_images` -> `02_extracted_data/csv_for_origin`
2. `02_extracted_data/csv_for_origin` -> `04_figures_origin/emf` and `04_figures_origin/png`
3. `05_visio_diagrams/json` -> `05_visio_diagrams/vsdx`, `05_visio_diagrams/emf`, and `05_visio_diagrams/check_png`

## 4. Faster render-only loop

When CSV and JSON files already exist:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_all.ps1 -SkipExtract -Force
```

## 5. Focused runs

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\export_origin_figures.ps1 -FigureId 3_20 -Force
powershell -ExecutionPolicy Bypass -File .\scripts\export_visio_diagrams.ps1 -DiagramId 3_61_1 -Force
```

## 6. Optional Codex skill install

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -InstallSkill
```
