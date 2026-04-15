from pathlib import Path
import polars as pl


DATA_DIR = Path("data")


def _read_csv(
    path: Path, schema_overrides: dict[str, pl.DataType] | None = None
) -> pl.DataFrame:
    """Read CSVs with safer defaults for mixed-type CSMAR fields."""
    return pl.read_csv(
        path,
        infer_schema_length=None,
        try_parse_dates=True,
        null_values=["", "NULL", "null", "-9666"],
        schema_overrides=schema_overrides,
    )


def read_company() -> pl.DataFrame:
    return _read_csv(
        DATA_DIR / "STK_LISTEDCOINFOANL.csv",
        schema_overrides={
            "Stkcd": pl.Utf8,
            "PROVINCECODE": pl.Utf8,
            "CITYCODE": pl.Utf8,
        },
    )


def read_5a() -> pl.DataFrame:
    return _read_csv(
        DATA_DIR / "NSS_AScenicSpot.csv",
        schema_overrides={
            "ProvinceCode": pl.Utf8,
            "CityCode": pl.Utf8,
            "CountyCode": pl.Utf8,
        },
    )


def read_control(typrep: str = "A", quarter_only: bool = True) -> pl.DataFrame:
    df = _read_csv(
        DATA_DIR / "FS_Combas.csv",
        schema_overrides={
            "FS_Combas.Stkcd": pl.Utf8,
        },
    )
    typrep_col = "FS_Combas.Typrep"
    accper_col = "FS_Combas.Accper"
    if typrep and typrep_col in df.columns:
        df = df.filter(pl.col(typrep_col) == typrep)

    if quarter_only and accper_col in df.columns:
        df = (
            df.with_columns(
                pl.col(accper_col).cast(pl.Date, strict=False).alias(accper_col)
            )
            .filter(pl.col(accper_col).is_not_null())
            .filter(pl.col(accper_col).dt.month().is_in([3, 6, 9, 12]))
        )
    return df


def read_value() -> pl.DataFrame:
    return _read_csv(
        DATA_DIR / "FI_T10.csv",
        schema_overrides={
            "Stkcd": pl.Utf8,
        },
    )


def read_school() -> pl.DataFrame:
    path = DATA_DIR / "书院数量.xlsx"
    if not path.exists():
        return pl.DataFrame()
    try:
        df = pl.read_excel(path)
        if "Province" in df.columns:
            df = df.filter(pl.col("Province") != "省份名称")
        for col in ["Proacade", "Citacade", "Regacade"]:
            if col in df.columns:
                df = df.with_columns(
                    pl.col(col).cast(pl.Int64, strict=False).alias(col)
                )
        return df
    except Exception as exc:  # pragma: no cover
        print(f"[warn] read_school failed: {exc}")
        return pl.DataFrame()




def read_gdp() -> pl.DataFrame:
    path = DATA_DIR / "CRE_Gdpct.csv"
    if not path.exists():
        return pl.DataFrame()
    return _read_csv(
        path,
        schema_overrides={
            "Ctnm_id": pl.Utf8,
            "Sgnyea": pl.Int64,
            "Gdpct01": pl.Float64,
            "GDP_PerCapita": pl.Float64,
        },
    )

def read_rdls() -> pl.DataFrame:
    path = DATA_DIR / "Rdls.xlsx"
    if not path.exists():
        return pl.DataFrame()
    try:
        df = pl.read_excel(path, engine="xlsx2csv")
        return df.with_columns(
            pl.col("Code").cast(pl.Utf8, strict=False),
            pl.col("Rdls").cast(pl.Float64, strict=False),
        )
    except Exception as exc:
        try:
            df = pl.read_excel(path)
            # handle difference between calamine or fastexcel or openpyxl
            return df.with_columns(
                pl.col("Code").cast(pl.Utf8, strict=False),
                pl.col("Rdls").cast(pl.Float64, strict=False),
            )
        except Exception as exc2:
            print(f"[warn] read_rdls failed: {exc2}")
            return pl.DataFrame()

def read_guba() -> pl.DataFrame:
    path = DATA_DIR / "GUBA" / "guba_monthly_avg.csv"
    if not path.exists():
        print(
            "[guba] monthly csv not found. "
            "Run `python read_guba.py` to build data/GUBA/guba_monthly_avg.csv first."
        )
        return pl.DataFrame()
    return _read_csv(
        path,
        schema_overrides={
            "Scode": pl.Utf8,
        },
    )


def _to_quarter_label_expr(date_col: str) -> pl.Expr:
    return (
        pl.col(date_col).dt.year().cast(pl.Utf8)
        + "Q"
        + pl.col(date_col).dt.quarter().cast(pl.Utf8)
    )


def profile_quarter_frequency(df: pl.DataFrame, date_col: str, title: str) -> None:
    if date_col not in df.columns:
        print(f"[{title}] missing date column: {date_col}")
        return

    date_df = (
        df.select(pl.col(date_col).cast(pl.Date, strict=False).alias(date_col))
        .drop_nulls()
        .with_columns(
            [
                pl.col(date_col).dt.year().alias("year"),
                pl.col(date_col).dt.month().alias("month"),
                _to_quarter_label_expr(date_col).alias("quarter"),
            ]
        )
    )

    if date_df.is_empty():
        print(f"[{title}] no valid dates in {date_col}")
        return

    month_values = date_df.get_column("month").unique().sort().to_list()
    year_min = date_df.get_column("year").min()
    year_max = date_df.get_column("year").max()
    quarter_n = date_df.get_column("quarter").n_unique()
    is_quarterly = set(month_values).issubset({3, 6, 9, 12})

    print(f"[{title}] {date_col} years: {year_min} -> {year_max}")
    print(f"[{title}] months in data: {month_values}")
    print(f"[{title}] unique quarter points: {quarter_n}")
    print(f"[{title}] quarterly frequency check: {is_quarterly}")


def profile_dataframe(name: str, df: pl.DataFrame, head_rows: int = 3) -> None:
    print(f"\n===== {name} =====")
    print(f"shape: {df.shape}")
    print(f"columns ({len(df.columns)}): {df.columns}")
    if not df.is_empty():
        print(df.head(head_rows))


def profile_5a(df_5a: pl.DataFrame) -> None:
    grade_col = "ScenicSpotGrade"
    year_col = "GradeYear"
    sgn_year_col = "SgnYear"
    lon_col = "Longitude"
    lat_col = "Latitude"

    if grade_col not in df_5a.columns:
        return

    df5 = df_5a.filter(pl.col(grade_col) == "5A")
    print(f"[5A] 5A rows: {df5.height}")

    if df5.is_empty():
        return

    for col in [year_col, sgn_year_col]:
        if col in df5.columns:
            year_expr = pl.col(col).cast(pl.Int32, strict=False)
            print(
                f"[5A] {col} range: "
                f"{df5.select(year_expr.min()).item()} -> {df5.select(year_expr.max()).item()}"
            )

    if lon_col in df5.columns and lat_col in df5.columns:
        valid_geo = df5.filter(
            pl.col(lon_col).cast(pl.Float64, strict=False).is_not_null()
            & pl.col(lat_col).cast(pl.Float64, strict=False).is_not_null()
        ).height
        print(f"[5A] rows with valid lon/lat: {valid_geo}/{df5.height}")


def check_company_geo_columns(df_company: pl.DataFrame) -> None:
    lon_candidates = ["Longitude", "longitude", "lng", "经度"]
    lat_candidates = ["Latitude", "latitude", "lat", "纬度"]
    has_lon = [c for c in lon_candidates if c in df_company.columns]
    has_lat = [c for c in lat_candidates if c in df_company.columns]

    print(f"[company] lon columns found: {has_lon}")
    print(f"[company] lat columns found: {has_lat}")
    if not has_lon or not has_lat:
        print(
            "[company] warning: no explicit lon/lat columns, consider city code merge first."
        )


if __name__ == "__main__":
    company = read_company()
    scenic = read_5a()
    control = read_control(typrep="A")
    value = read_value()
    school = read_school()
    guba = read_guba()

    profile_dataframe("company", company)
    profile_dataframe("5a_scenic", scenic)
    profile_dataframe("control_typrep_A", control)
    profile_dataframe("value", value)
    profile_dataframe("school", school)
    profile_dataframe("guba", guba)

    profile_5a(scenic)
    check_company_geo_columns(company)
    profile_quarter_frequency(control, "FS_Combas.Accper", "control")
    profile_quarter_frequency(value, "Accper", "value")
