from __future__ import annotations

import argparse
import csv
from pathlib import Path

import cv2
import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]


def load_source_on_white(path: Path) -> np.ndarray:
    image = Image.open(path).convert("RGBA")
    white = Image.new("RGBA", image.size, (255, 255, 255, 255))
    rgb = Image.alpha_composite(white, image).convert("RGB")
    return np.array(rgb)[:, :, ::-1]


def compare_pair(source_path: Path, check_path: Path) -> dict[str, object]:
    source = load_source_on_white(source_path)
    check = cv2.imread(str(check_path), cv2.IMREAD_COLOR)
    if check is None:
        raise FileNotFoundError(f"Cannot read check PNG: {check_path}")

    resized = cv2.resize(check, (source.shape[1], source.shape[0]), interpolation=cv2.INTER_AREA)
    diff = resized.astype(np.int16) - source.astype(np.int16)
    abs_diff = np.abs(diff)
    return {
        "source_width": source.shape[1],
        "source_height": source.shape[0],
        "check_width": check.shape[1],
        "check_height": check.shape[0],
        "mae": float(np.mean(abs_diff)),
        "rmse": float(np.sqrt(np.mean(diff.astype(np.float32) ** 2))),
        "max_abs": int(np.max(abs_diff)),
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("figures", nargs="+")
    parser.add_argument("--project-root", default=str(ROOT))
    parser.add_argument("--csv-out")
    parser.add_argument("--append", action="store_true")
    args = parser.parse_args()

    root = Path(args.project_root)
    rows: list[dict[str, object]] = []
    for figure in args.figures:
        source_path = root / "01_origin_images" / f"{figure}.png"
        check_path = root / "04_figures_origin" / "png" / f"{figure}_final_emf_check.png"
        metrics = compare_pair(source_path, check_path)
        row = {"figure": figure, **metrics}
        rows.append(row)
        print(
            f"{figure}: mae={metrics['mae']:.3f} rmse={metrics['rmse']:.3f} "
            f"max_abs={metrics['max_abs']} "
            f"src={metrics['source_width']}x{metrics['source_height']} "
            f"check={metrics['check_width']}x{metrics['check_height']}"
        )

    if args.csv_out:
        out_path = Path(args.csv_out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        fieldnames = [
            "figure",
            "source_width",
            "source_height",
            "check_width",
            "check_height",
            "mae",
            "rmse",
            "max_abs",
        ]
        mode = "a" if args.append and out_path.exists() else "w"
        with out_path.open(mode, newline="", encoding="utf-8") as handle:
            writer = csv.DictWriter(handle, fieldnames=fieldnames)
            if mode == "w":
                writer.writeheader()
            writer.writerows(rows)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
