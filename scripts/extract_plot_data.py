from __future__ import annotations

import argparse
import csv
import math
import re
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Iterable

import cv2
import numpy as np


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SOURCE_DIR = ROOT / "01_origin_images"
DEFAULT_CSV_DIR = ROOT / "02_extracted_data" / "csv_for_origin"
DEFAULT_DEBUG_DIR = ROOT / "02_extracted_data" / "digitized_from_plots" / "debug_overlays"
DEFAULT_SUMMARY = ROOT / "02_extracted_data" / "digitized_from_plots" / "extraction_summary.csv"


@dataclass(frozen=True)
class Line:
    x0: int
    y0: int
    x1: int
    y1: int
    support: int

    @property
    def width(self) -> int:
        return self.x1 - self.x0

    @property
    def height(self) -> int:
        return self.y1 - self.y0

    @property
    def cx(self) -> float:
        return (self.x0 + self.x1) / 2

    @property
    def cy(self) -> float:
        return (self.y0 + self.y1) / 2


@dataclass(frozen=True)
class Panel:
    panel_id: int
    x0: int
    y0: int
    x1: int
    y1: int
    kind: str

    @property
    def width(self) -> int:
        return self.x1 - self.x0

    @property
    def height(self) -> int:
        return self.y1 - self.y0

    @property
    def area(self) -> int:
        return self.width * self.height


@dataclass
class OcrBox:
    text: str
    bbox: tuple[int, int, int, int]
    cx: float
    cy: float
    score: float


@dataclass
class OcrLabel:
    text: str
    value: float
    bbox: tuple[int, int, int, int]
    cx: float
    cy: float
    score: float
    had_minus: bool


@dataclass
class AxisFit:
    axis: str
    slope: float
    intercept: float
    inlier_count: int
    residual_mean: float
    pixel_min: float
    pixel_max: float
    value_min: float
    value_max: float

    def transform(self, pixel: float) -> float:
        return self.slope * pixel + self.intercept


@dataclass
class CurvePoints:
    panel_id: int
    curve_id: str
    color_group: str
    points: np.ndarray
    bbox: tuple[int, int, int, int]
    x_fit: AxisFit | None
    y_fit: AxisFit | None


COLOR_RANGES = [
    ("red", [(0, 11), (170, 180)]),
    ("orange", [(11, 25)]),
    ("yellow", [(25, 43)]),
    ("green", [(43, 88)]),
    ("cyan", [(88, 105)]),
    ("blue", [(105, 135)]),
    ("purple", [(135, 170)]),
]


def clean_edge_artifacts(bgr: np.ndarray) -> np.ndarray:
    """Remove scanner/page black blocks connected to image borders."""
    gray = cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
    edge_mask = (gray < 45).astype("uint8")
    num, labels, stats, _ = cv2.connectedComponentsWithStats(edge_mask, 8)
    clean = bgr.copy()
    h, w = gray.shape
    for idx in range(1, num):
        x, y, ww, hh, area = stats[idx]
        touches_edge = x <= 1 or y <= 1 or x + ww >= w - 2 or y + hh >= h - 2
        if touches_edge and area > 20:
            clean[labels == idx] = (255, 255, 255)
    return clean


def line_candidates(bgr: np.ndarray, threshold: int = 250) -> tuple[list[Line], list[Line]]:
    clean = clean_edge_artifacts(bgr)
    gray = cv2.cvtColor(clean, cv2.COLOR_BGR2GRAY)
    h, w = gray.shape
    mask = (gray < threshold).astype("uint8") * 255

    h_kernel = max(24, int(w * 0.04))
    v_kernel = max(24, int(h * 0.08))
    horizontal = cv2.morphologyEx(
        mask, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (h_kernel, 1))
    )
    vertical = cv2.morphologyEx(
        mask, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (1, v_kernel))
    )

    def extract_horizontal(mm: np.ndarray) -> list[Line]:
        contours, _ = cv2.findContours(mm, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        rows: list[Line] = []
        for contour in contours:
            x, y, ww, hh = cv2.boundingRect(contour)
            if ww < h_kernel:
                continue
            region = mm[y : y + hh, x : x + ww]
            counts = (region > 0).sum(axis=1)
            if counts.size == 0 or counts.max() < h_kernel:
                continue
            row_idx = int(counts.argmax())
            row = region[row_idx]
            xs = np.where(row > 0)[0]
            if xs.size < h_kernel:
                continue
            support = int(counts.max())
            # Allow tall contours when a curve touches a pale axis line; the best row is still stable.
            if hh > max(90, int(h * 0.22)) and support < max(120, int(w * 0.24)):
                continue
            rows.append(Line(x + int(xs.min()), y + row_idx, x + int(xs.max()) + 1, y + row_idx + 1, support))
        return sorted(rows, key=lambda line: (line.y0, line.x0))

    def extract_vertical(mm: np.ndarray) -> list[Line]:
        contours, _ = cv2.findContours(mm, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        cols: list[Line] = []
        for contour in contours:
            x, y, ww, hh = cv2.boundingRect(contour)
            if hh < v_kernel:
                continue
            region = mm[y : y + hh, x : x + ww]
            counts = (region > 0).sum(axis=0)
            if counts.size == 0 or counts.max() < v_kernel:
                continue
            col_idx = int(counts.argmax())
            col = region[:, col_idx]
            ys = np.where(col > 0)[0]
            if ys.size < v_kernel:
                continue
            support = int(counts.max())
            if ww > max(70, int(w * 0.15)) and support < max(90, int(h * 0.22)):
                continue
            cols.append(Line(x + col_idx, y + int(ys.min()), x + col_idx + 1, y + int(ys.max()) + 1, support))
        return sorted(cols, key=lambda line: (line.x0, line.y0))

    return extract_horizontal(horizontal), extract_vertical(vertical)


def rect_iou(a: tuple[int, int, int, int], b: tuple[int, int, int, int]) -> float:
    ax0, ay0, ax1, ay1 = a
    bx0, by0, bx1, by1 = b
    ix0, iy0 = max(ax0, bx0), max(ay0, by0)
    ix1, iy1 = min(ax1, bx1), min(ay1, by1)
    inter = max(0, ix1 - ix0) * max(0, iy1 - iy0)
    aa = max(0, ax1 - ax0) * max(0, ay1 - ay0)
    bb = max(0, bx1 - bx0) * max(0, by1 - by0)
    return inter / (aa + bb - inter + 1e-6)


def detect_panels(bgr: np.ndarray) -> tuple[list[Panel], list[Line], list[Line]]:
    h, w = bgr.shape[:2]
    h_lines, v_lines = line_candidates(bgr)
    tol = max(7, min(w, h) * 0.025)
    candidates: list[tuple[tuple[int, int, int, int], str, float]] = []

    def add_candidate(rect: tuple[float, float, float, float], kind: str, score: float) -> None:
        x0, y0, x1, y1 = (int(round(v)) for v in rect)
        ww, hh = x1 - x0, y1 - y0
        aspect = ww / max(1, hh)
        legend_like = aspect > 7.0 and hh < max(95, h * 0.22)
        if ww >= 70 and hh >= 70 and not legend_like and x0 >= 0 and y0 >= 0 and x1 <= w and y1 <= h:
            candidates.append(((x0, y0, x1, y1), kind, score + ww * hh))

    for horizontal in h_lines:
        hx0, hx1, hy = horizontal.x0, horizontal.x1, horizontal.cy
        if horizontal.width < 70:
            continue
        for vertical in v_lines:
            vx, vy0, vy1 = vertical.cx, vertical.y0, vertical.y1
            if vertical.height < 70:
                continue

            support = horizontal.support + vertical.support
            # Top/bottom/left/right axes, plus the common case where x=0/y=0 axes cross inside the plot.
            if abs(hx0 - vx) <= tol and vy0 - tol <= hy <= vy1 + tol:
                add_candidate((vx, vy0, hx1, vy1), "left_cross", support)
            if abs(hx1 - vx) <= tol and vy0 - tol <= hy <= vy1 + tol:
                add_candidate((hx0, vy0, vx, vy1), "right_cross", support)
            if abs(vy0 - hy) <= tol and hx0 - tol <= vx <= hx1 + tol:
                add_candidate((hx0, hy, hx1, vy1), "top_cross", support)
            if abs(vy1 - hy) <= tol and hx0 - tol <= vx <= hx1 + tol:
                add_candidate((hx0, vy0, hx1, hy), "bottom_cross", support)

    candidates = sorted(candidates, key=lambda item: item[2], reverse=True)
    kept: list[tuple[tuple[int, int, int, int], str, float]] = []
    for rect, kind, score in candidates:
        if all(rect_iou(rect, other[0]) < 0.55 for other in kept):
            kept.append((rect, kind, score))

    filtered: list[tuple[tuple[int, int, int, int], str, float]] = []
    for rect, kind, score in kept:
        area = max(1, (rect[2] - rect[0]) * (rect[3] - rect[1]))
        contained = False
        for other, _, _ in kept:
            if other == rect:
                continue
            ix0, iy0 = max(rect[0], other[0]), max(rect[1], other[1])
            ix1, iy1 = min(rect[2], other[2]), min(rect[3], other[3])
            inter = max(0, ix1 - ix0) * max(0, iy1 - iy0)
            other_area = max(1, (other[2] - other[0]) * (other[3] - other[1]))
            if inter / area > 0.85 and other_area > area * 1.3:
                contained = True
                break
        if not contained:
            filtered.append((rect, kind, score))

    panels = [
        Panel(idx + 1, rect[0], rect[1], rect[2], rect[3], kind)
        for idx, (rect, kind, _) in enumerate(sorted(filtered, key=lambda item: (item[0][1], item[0][0])))
    ]

    if not panels:
        panels = [fallback_panel(bgr)]
    return panels, h_lines, v_lines


def fallback_panel(bgr: np.ndarray) -> Panel:
    clean = clean_edge_artifacts(bgr)
    gray = cv2.cvtColor(clean, cv2.COLOR_BGR2GRAY)
    nonwhite = gray < 248
    ys, xs = np.where(nonwhite)
    h, w = gray.shape
    if xs.size == 0:
        return Panel(1, 0, 0, w - 1, h - 1, "fallback_full")
    x0, x1 = int(max(0, np.percentile(xs, 3))), int(min(w - 1, np.percentile(xs, 98)))
    y0, y1 = int(max(0, np.percentile(ys, 3))), int(min(h - 1, np.percentile(ys, 98)))
    return Panel(1, x0, y0, x1, y1, "fallback_bbox")


def import_ocr():
    try:
        from rapidocr_onnxruntime import RapidOCR
    except Exception:
        return None
    return RapidOCR()


def parse_axis_number(text: str) -> tuple[float, bool] | None:
    raw = text.strip()
    if not raw:
        return None
    if re.search(r"[A-Za-z\u4e00-\u9fff]", raw):
        numeric_chars = len(re.findall(r"[\d\.\-−—+:%％]", raw))
        if numeric_chars / max(1, len(raw)) < 0.68:
            return None

    normalized = raw
    normalized = normalized.replace("−", "-").replace("—", "-").replace("–", "-")
    normalized = normalized.replace("O", "0").replace("o", "0")
    normalized = normalized.replace("，", ".").replace(",", ".")
    normalized = normalized.replace("：", ":")
    normalized = re.sub(r"(?<=\d)\s+(?=\d)", "", normalized)
    normalized = re.sub(r"(?<=\d)[:：](?=\d)", "", normalized)
    normalized = normalized.replace("%", "").replace("％", "")
    had_minus = "-" in normalized
    matches = re.findall(r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[Ee][-+]?\d+)?", normalized)
    if not matches:
        return None
    try:
        return float(matches[0]), had_minus
    except ValueError:
        return None


def ocr_labels(image_path: Path, ocr_engine) -> tuple[list[OcrLabel], list[OcrBox]]:
    if ocr_engine is None:
        return [], []
    try:
        result, _ = ocr_engine(str(image_path))
    except Exception:
        return [], []
    labels: list[OcrLabel] = []
    boxes: list[OcrBox] = []
    for item in result or []:
        box, text, score_text = item
        try:
            score = float(score_text)
        except Exception:
            score = 0.0
        if score < 0.42:
            continue
        pts = np.asarray(box, dtype=float)
        x0, y0 = np.floor(pts.min(axis=0)).astype(int)
        x1, y1 = np.ceil(pts.max(axis=0)).astype(int)
        boxes.append(OcrBox(text=text, bbox=(x0, y0, x1, y1), cx=float((x0 + x1) / 2), cy=float((y0 + y1) / 2), score=score))
        parsed = parse_axis_number(text)
        if parsed is None:
            continue
        value, had_minus = parsed
        labels.append(
            OcrLabel(
                text=text,
                value=value,
                bbox=(x0, y0, x1, y1),
                cx=float((x0 + x1) / 2),
                cy=float((y0 + y1) / 2),
                score=score,
                had_minus=had_minus,
            )
        )
    return labels, boxes


def axis_lines_for_panel(panel: Panel, h_lines: list[Line], v_lines: list[Line]) -> tuple[list[Line], list[Line]]:
    h_inside = [
        line
        for line in h_lines
        if line.width >= panel.width * 0.45
        and line.x0 <= panel.x0 + panel.width * 0.18
        and line.x1 >= panel.x1 - panel.width * 0.18
        and panel.y0 - 6 <= line.cy <= panel.y1 + 6
    ]
    v_inside = [
        line
        for line in v_lines
        if line.height >= panel.height * 0.45
        and line.y0 <= panel.y0 + panel.height * 0.18
        and line.y1 >= panel.y1 - panel.height * 0.18
        and panel.x0 - 6 <= line.cx <= panel.x1 + 6
    ]
    return h_inside, v_inside


def labels_for_panel(
    panel: Panel, labels: list[OcrLabel], h_lines: list[Line], v_lines: list[Line]
) -> tuple[list[OcrLabel], list[OcrLabel]]:
    h_inside, v_inside = axis_lines_for_panel(panel, h_lines, v_lines)
    x_axis_ys = [panel.y0, panel.y1] + [line.cy for line in h_inside]
    y_axis_xs = [panel.x0, panel.x1] + [line.cx for line in v_inside]
    x_labels: list[OcrLabel] = []
    y_labels: list[OcrLabel] = []

    for label in labels:
        x0, y0, x1, y1 = label.bbox
        bw, bh = x1 - x0, y1 - y0
        if bw > panel.width * 0.25 or bh > panel.height * 0.16:
            continue
        in_x_span = panel.x0 - 12 <= label.cx <= panel.x1 + 12
        in_y_span = panel.y0 - 16 <= label.cy <= panel.y1 + 16
        if in_x_span and min(abs(label.cy - axis_y) for axis_y in x_axis_ys) <= max(30, panel.height * 0.12):
            # Avoid values from equations in the plot body.
            if label.cy <= panel.y0 + panel.height * 0.22 or label.cy >= panel.y1 - panel.height * 0.22 or any(
                abs(label.cy - axis_y) <= 34 for axis_y in x_axis_ys
            ):
                x_labels.append(label)
        side_margin = max(10.0, panel.width * 0.045)
        if in_y_span and min(abs(label.cx - axis_x) for axis_x in y_axis_xs) <= max(42, panel.width * 0.1):
            if label.cx <= panel.x0 + side_margin or label.cx >= panel.x1 - side_margin:
                y_labels.append(label)

    # Common OCR issue: missing minus signs on depth axes. Fix only large positive labels below a zero/top axis.
    y_labels = [replace(label) for label in y_labels]
    if any(label.had_minus or label.value < 0 for label in y_labels):
        h_inside_sorted = sorted(h_inside, key=lambda line: line.support, reverse=True)
        zero_axis_y = h_inside_sorted[0].cy if h_inside_sorted else panel.y0
        zero_labels = [label.cy for label in y_labels if abs(label.value) < 1e-9]
        if zero_labels:
            zero_axis_y = min(zero_labels, key=lambda yy: abs(yy - zero_axis_y))
        for label in y_labels:
            if label.value > 5 and label.cy > zero_axis_y + 5 and not label.had_minus:
                label.value = -abs(label.value)

    return x_labels, y_labels


def robust_linear_fits(axis: str, points: list[tuple[float, float]], max_fits: int = 3) -> list[AxisFit]:
    remaining = [(float(pix), float(value)) for pix, value in points if math.isfinite(pix) and math.isfinite(value)]
    fits: list[AxisFit] = []
    for _ in range(max_fits):
        if len(remaining) < 2:
            break
        pixels = np.array([p for p, _ in remaining], dtype=float)
        values = np.array([v for _, v in remaining], dtype=float)
        value_range = max(1e-9, float(values.max() - values.min()))
        best: tuple[int, float, np.ndarray, float, float] | None = None

        for i in range(len(remaining)):
            for j in range(i + 1, len(remaining)):
                p1, v1 = remaining[i]
                p2, v2 = remaining[j]
                if abs(p2 - p1) < 8 or abs(v2 - v1) < 1e-12:
                    continue
                slope = (v2 - v1) / (p2 - p1)
                intercept = v1 - slope * p1
                residuals = np.abs(slope * pixels + intercept - values)
                tolerance = max(value_range * 0.045, 0.04)
                inliers = residuals <= tolerance
                count = int(inliers.sum())
                mean_resid = float(residuals[inliers].mean()) if count else float("inf")
                score = (count, -mean_resid)
                if best is None or score > (best[0], -best[1]):
                    best = (count, mean_resid, inliers, slope, intercept)

        if best is None or best[0] < 2:
            break

        count, _, inliers, _, _ = best
        pix_in = pixels[inliers]
        val_in = values[inliers]
        if len(np.unique(np.round(pix_in, 2))) < 2:
            break
        slope, intercept = np.polyfit(pix_in, val_in, 1)
        residuals = np.abs(slope * pix_in + intercept - val_in)
        fits.append(
            AxisFit(
                axis=axis,
                slope=float(slope),
                intercept=float(intercept),
                inlier_count=int(count),
                residual_mean=float(residuals.mean()) if residuals.size else 0.0,
                pixel_min=float(pix_in.min()),
                pixel_max=float(pix_in.max()),
                value_min=float(val_in.min()),
                value_max=float(val_in.max()),
            )
        )
        remaining = [item for item, keep in zip(remaining, ~inliers, strict=False) if keep]
    return sorted(fits, key=lambda fit: (fit.inlier_count, -fit.residual_mean), reverse=True)


def choose_fit(fits: list[AxisFit], pixel_min: float, pixel_max: float) -> AxisFit | None:
    if not fits:
        return None
    if len(fits) == 1:
        return fits[0]
    best_fit = fits[0]
    best_score = -1.0
    for fit in fits:
        f0, f1 = sorted((fit.pixel_min, fit.pixel_max))
        c0, c1 = sorted((pixel_min, pixel_max))
        pad = max(8.0, (f1 - f0) * 0.18)
        f0 -= pad
        f1 += pad
        overlap = max(0.0, min(f1, c1) - max(f0, c0))
        score = overlap / max(1.0, c1 - c0)
        score += fit.inlier_count * 0.02
        if score > best_score:
            best_score = score
            best_fit = fit
    return best_fit


def add_inferred_zero_anchors(panel: Panel, x_labels: list[OcrLabel], y_labels: list[OcrLabel]) -> tuple[list[tuple[float, float]], list[tuple[float, float]]]:
    x_points = [(label.cx, label.value) for label in x_labels]
    y_points = [(label.cy, label.value) for label in y_labels]

    if x_labels and not any(abs(label.value) < 1e-9 for label in x_labels):
        values = [label.value for label in x_labels]
        first_label_x = min(label.cx for label in x_labels)
        if min(values) > 0 and first_label_x > panel.x0 + panel.width * 0.08:
            x_points.append((float(panel.x0), 0.0))

    if y_labels and not any(abs(label.value) < 1e-9 for label in y_labels):
        values = [label.value for label in y_labels]
        first_label_y = min(label.cy for label in y_labels)
        has_negative_scale = any(value < 0 for value in values) and max(values) <= 5
        if (max(values) < 0 or has_negative_scale) and first_label_y > panel.y0 + panel.height * 0.08:
            y_points.append((float(panel.y0), 0.0))

    return x_points, y_points


def skeletonize(mask: np.ndarray) -> np.ndarray:
    img = (mask > 0).astype("uint8") * 255
    skel = np.zeros_like(img)
    element = cv2.getStructuringElement(cv2.MORPH_CROSS, (3, 3))
    for _ in range(300):
        opened = cv2.morphologyEx(img, cv2.MORPH_OPEN, element)
        temp = cv2.subtract(img, opened)
        skel = cv2.bitwise_or(skel, temp)
        img = cv2.erode(img, element)
        if cv2.countNonZero(img) == 0:
            break
    return skel


def remove_small_components(mask: np.ndarray, min_area: int, min_span: int) -> np.ndarray:
    num, labels, stats, _ = cv2.connectedComponentsWithStats((mask > 0).astype("uint8"), 8)
    cleaned = np.zeros_like(mask, dtype="uint8")
    for idx in range(1, num):
        x, y, ww, hh, area = stats[idx]
        if area >= min_area and max(ww, hh) >= min_span:
            cleaned[labels == idx] = 255
    return cleaned


def mask_ocr_boxes(mask: np.ndarray, panel: Panel, labels: Iterable[OcrBox | OcrLabel], pad: int = 3) -> np.ndarray:
    out = mask.copy()
    for label in labels:
        x0, y0, x1, y1 = label.bbox
        ix0 = max(panel.x0, x0 - pad) - panel.x0
        iy0 = max(panel.y0, y0 - pad) - panel.y0
        ix1 = min(panel.x1, x1 + pad) - panel.x0
        iy1 = min(panel.y1, y1 + pad) - panel.y0
        if ix1 > ix0 and iy1 > iy0:
            out[iy0:iy1, ix0:ix1] = 0
    return out


def curve_masks_for_panel(bgr: np.ndarray, panel: Panel, text_boxes: list[OcrBox]) -> list[tuple[str, np.ndarray]]:
    crop = clean_edge_artifacts(bgr)[panel.y0 : panel.y1, panel.x0 : panel.x1]
    hsv = cv2.cvtColor(crop, cv2.COLOR_BGR2HSV)
    gray = cv2.cvtColor(crop, cv2.COLOR_BGR2GRAY)
    chroma = crop.max(axis=2) - crop.min(axis=2)
    sat = hsv[:, :, 1]
    val = hsv[:, :, 2]
    hue = hsv[:, :, 0]

    margin = np.ones(gray.shape, dtype="uint8") * 255
    border = 3
    margin[:border, :] = 0
    margin[-border:, :] = 0
    margin[:, :border] = 0
    margin[:, -border:] = 0

    low_sat = ((sat < 45) & (gray < 252)).astype("uint8") * 255
    h_kernel = max(16, panel.width // 9)
    v_kernel = max(16, panel.height // 8)
    horizontal = cv2.morphologyEx(
        low_sat, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (h_kernel, 1))
    )
    vertical = cv2.morphologyEx(
        low_sat, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_RECT, (1, v_kernel))
    )
    axes_grid = cv2.dilate(cv2.bitwise_or(horizontal, vertical), cv2.getStructuringElement(cv2.MORPH_RECT, (3, 3)))

    # Many source images are screenshots with very pale anti-aliased colored lines.
    # Chroma is more reliable than saturation alone for recovering those edge pixels.
    colored_base = ((sat > 18) & (chroma > 8) & (val < 254)).astype("uint8") * 255
    colored_base = cv2.bitwise_and(colored_base, margin)
    colored_base = mask_ocr_boxes(colored_base, panel, text_boxes, pad=9)

    dark_base = ((gray < 145) & (sat < 95)).astype("uint8") * 255
    dark_base = cv2.bitwise_and(dark_base, cv2.bitwise_not(axes_grid))
    dark_base = cv2.bitwise_and(dark_base, margin)
    dark_base = mask_ocr_boxes(dark_base, panel, text_boxes, pad=10)

    masks: list[tuple[str, np.ndarray]] = []
    for color_name, ranges in COLOR_RANGES:
        color_mask = np.zeros_like(gray, dtype="uint8")
        for lo, hi in ranges:
            color_mask |= (((hue >= lo) & (hue < hi)).astype("uint8") * 255)
        color_mask = cv2.bitwise_and(color_mask, colored_base)
        color_mask = cv2.morphologyEx(color_mask, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
        color_mask = cv2.dilate(color_mask, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2, 2)))
        color_mask = remove_small_components(color_mask, min_area=max(3, panel.area // 30000), min_span=2)
        if cv2.countNonZero(color_mask) > max(12, panel.area // 20000):
            masks.append((color_name, color_mask))

    dark_base = remove_small_components(dark_base, min_area=max(8, panel.area // 18000), min_span=6)
    if cv2.countNonZero(dark_base) > max(12, panel.area // 22000):
        masks.append(("black", dark_base))

    return masks


def extract_curves(
    bgr: np.ndarray,
    panel: Panel,
    text_boxes: list[OcrBox],
    x_fits: list[AxisFit],
    y_fits: list[AxisFit],
) -> list[CurvePoints]:
    curves: list[CurvePoints] = []
    for color_name, mask in curve_masks_for_panel(bgr, panel, text_boxes):
        closed = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3, 3)))
        skel = skeletonize(closed)
        if cv2.countNonZero(skel) == 0:
            skel = mask
        ys, xs = np.where(skel > 0)
        if xs.size < 5:
            continue
        points = np.column_stack((xs + panel.x0, ys + panel.y0)).astype(float)
        x_min, y_min = points.min(axis=0)
        x_max, y_max = points.max(axis=0)
        if (x_max - x_min < 4 and y_max - y_min < 4) or len(points) < 5:
            continue
        # Sort as a point cloud. Multi-valued curves are still preserved because every skeleton point is kept.
        if (x_max - x_min) >= (y_max - y_min):
            order = np.lexsort((points[:, 1], points[:, 0]))
        else:
            order = np.lexsort((points[:, 0], points[:, 1]))
        points = points[order]
        if len(points) > 1600:
            keep = np.linspace(0, len(points) - 1, 1600).round().astype(int)
            points = points[keep]
        x_fit = choose_fit(x_fits, x_min, x_max)
        y_fit = choose_fit(y_fits, y_min, y_max)
        curve_id = f"panel{panel.panel_id}_{color_name}"
        curves.append(
            CurvePoints(
                panel_id=panel.panel_id,
                curve_id=curve_id,
                color_group=color_name,
                points=points,
                bbox=(int(x_min), int(y_min), int(x_max), int(y_max)),
                x_fit=x_fit,
                y_fit=y_fit,
            )
        )
    return curves


def write_csv(image_name: str, csv_path: Path, panels: list[Panel], curves: list[CurvePoints]) -> None:
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    with csv_path.open("w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.writer(handle)
        writer.writerow(
            [
                "image_name",
                "panel_id",
                "curve_id",
                "color_group",
                "point_order",
                "x",
                "y",
                "x_est",
                "y_est",
                "x_norm",
                "y_norm_top0",
                "y_norm_bottom0",
                "x_pixel",
                "y_pixel",
                "x_coord_mode",
                "y_coord_mode",
                "panel_x0",
                "panel_y0",
                "panel_x1",
                "panel_y1",
            ]
        )
        panel_map = {panel.panel_id: panel for panel in panels}
        for curve in curves:
            panel = panel_map[curve.panel_id]
            for idx, (x_pixel, y_pixel) in enumerate(curve.points, start=1):
                x_norm = (x_pixel - panel.x0) / max(1.0, panel.width)
                y_norm_top0 = (y_pixel - panel.y0) / max(1.0, panel.height)
                y_norm_bottom0 = 1.0 - y_norm_top0
                x_est = curve.x_fit.transform(x_pixel) if curve.x_fit else x_norm
                y_est = curve.y_fit.transform(y_pixel) if curve.y_fit else y_norm_top0
                writer.writerow(
                    [
                        image_name,
                        curve.panel_id,
                        curve.curve_id,
                        curve.color_group,
                        idx,
                        f"{x_est:.10g}",
                        f"{y_est:.10g}",
                        f"{x_est:.10g}",
                        f"{y_est:.10g}",
                        f"{x_norm:.10g}",
                        f"{y_norm_top0:.10g}",
                        f"{y_norm_bottom0:.10g}",
                        f"{x_pixel:.3f}",
                        f"{y_pixel:.3f}",
                        "ocr_est" if curve.x_fit else "normalized",
                        "ocr_est" if curve.y_fit else "normalized",
                        panel.x0,
                        panel.y0,
                        panel.x1,
                        panel.y1,
                    ]
                )


def draw_debug(
    bgr: np.ndarray,
    debug_path: Path,
    panels: list[Panel],
    curves: list[CurvePoints],
    x_labels_by_panel: dict[int, list[OcrLabel]],
    y_labels_by_panel: dict[int, list[OcrLabel]],
) -> None:
    debug = clean_edge_artifacts(bgr).copy()
    palette = {
        "red": (30, 30, 240),
        "orange": (0, 140, 255),
        "yellow": (0, 210, 210),
        "green": (40, 180, 40),
        "cyan": (210, 180, 0),
        "blue": (240, 90, 40),
        "purple": (200, 40, 200),
        "black": (0, 0, 0),
    }
    for panel in panels:
        cv2.rectangle(debug, (panel.x0, panel.y0), (panel.x1, panel.y1), (0, 180, 255), 2)
        cv2.putText(debug, f"P{panel.panel_id}", (panel.x0 + 4, panel.y0 + 18), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 140, 255), 2)
        for label in x_labels_by_panel.get(panel.panel_id, []):
            cv2.rectangle(debug, label.bbox[:2], label.bbox[2:], (255, 0, 0), 1)
        for label in y_labels_by_panel.get(panel.panel_id, []):
            cv2.rectangle(debug, label.bbox[:2], label.bbox[2:], (0, 180, 0), 1)
    for curve in curves:
        color = palette.get(curve.color_group, (80, 80, 80))
        pts = curve.points.round().astype(int)
        for point in pts[:: max(1, len(pts) // 700)]:
            cv2.circle(debug, tuple(point), 1, color, -1)
    debug_path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(debug_path), debug)


def process_image(image_path: Path, csv_dir: Path, debug_dir: Path, ocr_engine) -> dict[str, object]:
    bgr = cv2.imread(str(image_path), cv2.IMREAD_COLOR)
    if bgr is None:
        raise RuntimeError(f"Cannot read image: {image_path}")

    panels, h_lines, v_lines = detect_panels(bgr)
    labels, text_boxes = ocr_labels(image_path, ocr_engine)
    curves: list[CurvePoints] = []
    x_labels_by_panel: dict[int, list[OcrLabel]] = {}
    y_labels_by_panel: dict[int, list[OcrLabel]] = {}
    fit_counts: list[str] = []

    for panel in panels:
        x_labels, y_labels = labels_for_panel(panel, labels, h_lines, v_lines)
        x_labels_by_panel[panel.panel_id] = x_labels
        y_labels_by_panel[panel.panel_id] = y_labels
        x_points, y_points = add_inferred_zero_anchors(panel, x_labels, y_labels)
        x_fits = robust_linear_fits("x", x_points)
        y_fits = robust_linear_fits("y", y_points)
        fit_counts.append(f"P{panel.panel_id}:x{len(x_fits)}/y{len(y_fits)}")
        curves.extend(extract_curves(bgr, panel, text_boxes, x_fits, y_fits))

    csv_path = csv_dir / f"{image_path.stem}.csv"
    write_csv(image_path.name, csv_path, panels, curves)
    debug_path = debug_dir / f"{image_path.stem}_debug.png"
    draw_debug(bgr, debug_path, panels, curves, x_labels_by_panel, y_labels_by_panel)

    return {
        "image": image_path.name,
        "csv": str(csv_path),
        "debug": str(debug_path),
        "panels": len(panels),
        "curves": len(curves),
        "points": sum(len(curve.points) for curve in curves),
        "panel_kinds": ";".join(panel.kind for panel in panels),
        "fit_counts": ";".join(fit_counts),
    }


def write_summary(rows: list[dict[str, object]], summary_path: Path) -> None:
    summary_path.parent.mkdir(parents=True, exist_ok=True)
    with summary_path.open("w", newline="", encoding="utf-8-sig") as handle:
        fieldnames = ["image", "panels", "curves", "points", "panel_kinds", "fit_counts", "csv", "debug"]
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    parser = argparse.ArgumentParser(description="Automatically digitize plot curves from PNG images.")
    parser.add_argument("--source-dir", type=Path, default=DEFAULT_SOURCE_DIR)
    parser.add_argument("--csv-dir", type=Path, default=DEFAULT_CSV_DIR)
    parser.add_argument("--debug-dir", type=Path, default=DEFAULT_DEBUG_DIR)
    parser.add_argument("--summary", type=Path, default=DEFAULT_SUMMARY)
    parser.add_argument("--no-ocr", action="store_true", help="Skip OCR and output normalized/pixel coordinates only.")
    args = parser.parse_args()

    image_paths = sorted(args.source_dir.glob("*.png"))
    args.csv_dir.mkdir(parents=True, exist_ok=True)
    args.debug_dir.mkdir(parents=True, exist_ok=True)

    ocr_engine = None if args.no_ocr else import_ocr()
    rows: list[dict[str, object]] = []
    for idx, image_path in enumerate(image_paths, start=1):
        print(f"[{idx}/{len(image_paths)}] {image_path.name}")
        rows.append(process_image(image_path, args.csv_dir, args.debug_dir, ocr_engine))
    write_summary(rows, args.summary)
    print(f"Summary: {args.summary}")


if __name__ == "__main__":
    main()
