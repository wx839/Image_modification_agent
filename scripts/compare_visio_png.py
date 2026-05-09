from __future__ import annotations

import argparse
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]


def load_rgb_on_white(path: Path) -> np.ndarray:
    image = Image.open(path).convert("RGBA")
    white = Image.new("RGBA", image.size, (255, 255, 255, 255))
    return np.array(Image.alpha_composite(white, image).convert("RGB"))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project-root", default=str(ROOT))
    parser.add_argument("--diagram-id", default="3_61_1")
    parser.add_argument("--source")
    parser.add_argument("--check")
    parser.add_argument("--overlay-out")
    parser.add_argument("--diff-out")
    parser.add_argument("--metrics-out")
    parser.add_argument("--ignore-border-px", type=int, default=6)
    args = parser.parse_args()

    root = Path(args.project_root)
    diagram_id = args.diagram_id
    source_path = Path(args.source) if args.source else root / "visio" / f"{diagram_id}.png"
    check_path = Path(args.check) if args.check else root / "05_visio_diagrams" / "check_png" / f"{diagram_id}_check.png"
    overlay_path = Path(args.overlay_out) if args.overlay_out else root / "05_visio_diagrams" / "exports" / f"{diagram_id}_overlay.png"
    diff_path = Path(args.diff_out) if args.diff_out else root / "05_visio_diagrams" / "exports" / f"{diagram_id}_diff.png"
    metrics_path = Path(args.metrics_out) if args.metrics_out else root / "05_visio_diagrams" / "exports" / f"{diagram_id}_metrics.json"

    source = load_rgb_on_white(source_path)
    check_bgr = cv2.imread(str(check_path), cv2.IMREAD_COLOR)
    if check_bgr is None:
        raise FileNotFoundError(f"Cannot read check PNG: {check_path}")
    check = cv2.cvtColor(check_bgr, cv2.COLOR_BGR2RGB)
    check_resized = cv2.resize(check, (source.shape[1], source.shape[0]), interpolation=cv2.INTER_AREA)

    diff = check_resized.astype(np.int16) - source.astype(np.int16)
    abs_diff = np.abs(diff).astype(np.uint8)
    gray_diff = np.max(abs_diff, axis=2)
    heat = cv2.applyColorMap(gray_diff, cv2.COLORMAP_INFERNO)
    heat_rgb = cv2.cvtColor(heat, cv2.COLOR_BGR2RGB)
    overlay = cv2.addWeighted(source, 0.55, check_resized, 0.45, 0)

    overlay_path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(overlay).save(overlay_path)
    Image.fromarray(heat_rgb).save(diff_path)

    ink_mask = np.min(source, axis=2) < 245
    border = max(0, args.ignore_border_px)
    if border:
        inner_diff = diff[border:-border, border:-border]
    else:
        inner_diff = diff
    metrics = {
        "source": str(source_path),
        "check": str(check_path),
        "source_width": int(source.shape[1]),
        "source_height": int(source.shape[0]),
        "check_width": int(check.shape[1]),
        "check_height": int(check.shape[0]),
        "mae_all": float(np.mean(np.abs(diff))),
        "rmse_all": float(np.sqrt(np.mean(diff.astype(np.float32) ** 2))),
        "ignore_border_px": border,
        "mae_inner": float(np.mean(np.abs(inner_diff))),
        "rmse_inner": float(np.sqrt(np.mean(inner_diff.astype(np.float32) ** 2))),
        "max_abs": int(np.max(np.abs(diff))),
        "ink_pixel_count": int(np.count_nonzero(ink_mask)),
        "mae_on_source_ink": float(np.mean(np.abs(diff)[ink_mask])) if np.any(ink_mask) else None,
        "overlay": str(overlay_path),
        "diff": str(diff_path),
    }
    metrics_path.write_text(json.dumps(metrics, indent=2, ensure_ascii=False), encoding="utf-8")

    print(
        f"mae_all={metrics['mae_all']:.3f} rmse_all={metrics['rmse_all']:.3f} "
        f"mae_inner={metrics['mae_inner']:.3f} rmse_inner={metrics['rmse_inner']:.3f} "
        f"max_abs={metrics['max_abs']} mae_on_source_ink={metrics['mae_on_source_ink']:.3f}"
    )
    print(f"overlay={overlay_path}")
    print(f"diff={diff_path}")
    print(f"metrics={metrics_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
