# Troubleshooting

## `System.Drawing` or EMF export fails

Run on Windows PowerShell. The plot exporter relies on Windows graphics APIs for deterministic EMF generation.

## `python` is not recognized

Install Python 3.10+ and reopen PowerShell, or replace `python` in the commands with the full path to `python.exe`.

## CSV extraction fails because OCR is unavailable

Use the default no-OCR path:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_all.ps1
```

or call:

```powershell
python .\scripts\extract_plot_data.py --no-ocr
```

## Visio export fails

Confirm Microsoft Visio is installed and can start normally. The script uses Visio COM automation to create `.vsdx`, `.emf`, and check `.png` files.

## Codex MCP config points to the wrong path

Regenerate local config after moving or cloning the project:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -ForceConfig
```

## GitHub upload warns about embedded repositories

`originlab-mcp` and `Office-Visio-MCP-Server` may contain their own `.git` directories if they were cloned separately. Before committing this repository, either:

- keep them as submodules, or
- remove their nested `.git` folders and vendor the source code as normal project files.

Virtual environments inside those tool folders are ignored and should not be committed.
