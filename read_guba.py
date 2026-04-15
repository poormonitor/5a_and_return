from __future__ import annotations

from argparse import ArgumentParser
from pathlib import Path

import polars as pl


DATA_DIR = Path("data")
GUBA_DIR = DATA_DIR / "GUBA"
DEFAULT_OUTPUT = GUBA_DIR / "guba_monthly_avg.csv"

KEY_COLS = ["Scode", "Coname", "Date"]
METRIC_COLS = [
    "Tpostnum",
    "Pospostnum",
    "Negpostnum",
    "Neupostnum",
    "Readnum",
    "Commentnum",
]
REQUIRED_COLS = KEY_COLS + METRIC_COLS


def iter_guba_excel_files(root: Path) -> list[Path]:
    if not root.exists():
        return []

    files: list[Path] = []
    for year_dir in sorted(root.iterdir(), key=lambda p: p.name):
        if not year_dir.is_dir() or not year_dir.name.isdigit():
            continue
        files.extend(sorted(year_dir.glob("*.xlsx"), key=lambda p: p.name))
    return files


def clean_guba_daily(df: pl.DataFrame) -> pl.DataFrame:
    missing = [col for col in REQUIRED_COLS if col not in df.columns]
    if missing:
        raise ValueError(f"missing required columns: {missing}")

    cleaned = (
        df.select(REQUIRED_COLS)
        .filter(pl.col("Scode").cast(pl.Utf8).str.contains(r"^\d{6}$"))
        .with_columns(
            [
                pl.col("Scode").cast(pl.Utf8).str.zfill(6).alias("Scode"),
                pl.col("Coname").cast(pl.Utf8).alias("Coname"),
                pl.col("Date").cast(pl.Date, strict=False).alias("Date"),
                *[
                    pl.col(col).cast(pl.Float64, strict=False).alias(col)
                    for col in METRIC_COLS
                ],
            ]
        )
        .drop_nulls(["Scode", "Date"])
    )
    return cleaned


def aggregate_monthly_sums(df_daily: pl.DataFrame) -> pl.DataFrame:
    month_col = "Month"
    return (
        df_daily.with_columns(pl.col("Date").dt.truncate("1mo").alias(month_col))
        .group_by(["Scode", month_col])
        .agg(
            [
                pl.col("Coname").drop_nulls().first().alias("Coname"),
                pl.len().alias("ObsDays"),
                *[
                    pl.col(col).sum().alias(f"{col}_sum")
                    for col in METRIC_COLS
                ],
            ]
        )
    )


def build_guba_monthly(root: Path = GUBA_DIR) -> pl.DataFrame:
    files = iter_guba_excel_files(root)
    if not files:
        print(f"[guba] no xlsx files found under {root}")
        return pl.DataFrame()

    monthly_sum_parts: list[pl.DataFrame] = []
    total_files = len(files)

    for idx, file_path in enumerate(files, start=1):
        print(f"[guba] ({idx}/{total_files}) reading: {file_path}")
        try:
            daily = clean_guba_daily(pl.read_excel(file_path))
            if daily.is_empty():
                continue
            monthly_sum_parts.append(aggregate_monthly_sums(daily))
        except Exception as exc:
            print(f"[warn] skip {file_path}: {exc}")

    if not monthly_sum_parts:
        return pl.DataFrame()

    monthly_sums = pl.concat(monthly_sum_parts, how="vertical_relaxed")
    monthly_sums = monthly_sums.group_by(["Scode", "Month"]).agg(
        [
            pl.col("Coname").drop_nulls().first().alias("Coname"),
            pl.col("ObsDays").sum().alias("ObsDays"),
            *[
                pl.col(f"{col}_sum").sum().alias(f"{col}_sum")
                for col in METRIC_COLS
            ],
        ]
    )

    monthly_avg = (
        monthly_sums.with_columns(
            [
                (pl.col(f"{col}_sum") / pl.col("ObsDays")).alias(f"{col}_mean")
                for col in METRIC_COLS
            ]
        )
        .select(
            [
                "Scode",
                "Coname",
                "Month",
                "ObsDays",
                *[f"{col}_mean" for col in METRIC_COLS],
            ]
        )
        .sort(["Scode", "Month"])
    )
    return monthly_avg


def write_guba_monthly_csv(
    output_path: Path = DEFAULT_OUTPUT,
    root: Path = GUBA_DIR,
) -> Path:
    monthly_avg = build_guba_monthly(root=root)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    monthly_avg.write_csv(output_path)
    print(f"[guba] monthly file saved: {output_path}")
    print(f"[guba] shape: {monthly_avg.shape}")
    return output_path


def parse_args() -> ArgumentParser:
    parser = ArgumentParser(description="Build monthly averaged GUBA data.")
    parser.add_argument(
        "--root",
        type=Path,
        default=GUBA_DIR,
        help="Directory containing yearly GUBA xlsx files.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT,
        help="Output CSV path for monthly aggregated GUBA data.",
    )
    return parser


if __name__ == "__main__":
    args = parse_args().parse_args()
    write_guba_monthly_csv(output_path=args.output, root=args.root)
