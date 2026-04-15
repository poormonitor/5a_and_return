from pathlib import Path

import numpy as np
import pandas as pd


DATA_DIR = Path("data")
COMPANY_PATH = DATA_DIR / "STK_LISTEDCOINFOANL.csv"
GDP_PATH = DATA_DIR / "CRE_Gdpct.csv"
RDLS_PATH = DATA_DIR / "Rdls.xlsx"
SCHOOL_PATH = DATA_DIR / "书院数量.xlsx"
GUBA_MONTHLY_PATH = DATA_DIR / "GUBA" / "guba_monthly_avg.csv"


def _read_csv(path: Path, dtype: dict[str, str] | None = None) -> pd.DataFrame:
    """Read CSV files with safer defaults for mixed-type CSMAR fields."""
    return pd.read_csv(
        path,
        dtype=dtype,
        low_memory=False,
        on_bad_lines="skip",
        keep_default_na=True,
        na_values=["", "NULL", "null", "-9666"],
    )


def _citycode_to_4(series: pd.Series) -> pd.Series:
    code = series.astype("string").str.strip()
    code = code.str.replace(r"\D", "", regex=True)
    code = code.where(code.str.len() >= 4)
    return code.str.slice(0, 4).str.zfill(4)


def read_company() -> pd.DataFrame:
    return _read_csv(
        COMPANY_PATH,
        dtype={
            "Symbol": "string",
            "Stkcd": "string",
            "PROVINCECODE": "string",
            "CITYCODE": "string",
        },
    )


def read_5a() -> pd.DataFrame:
    return _read_csv(
        DATA_DIR / "NSS_AScenicSpot.csv",
        dtype={
            "ProvinceCode": "string",
            "CityCode": "string",
            "CountyCode": "string",
        },
    )


def read_control(typrep: str = "A", quarter_only: bool = True) -> pd.DataFrame:
    df = _read_csv(
        DATA_DIR / "FS_Combas.csv",
        dtype={
            "FS_Combas.Stkcd": "string",
        },
    )

    typrep_col = "FS_Combas.Typrep"
    accper_col = "FS_Combas.Accper"

    if typrep and typrep_col in df.columns:
        df = df[df[typrep_col].astype("string") == typrep].copy()

    if quarter_only and accper_col in df.columns:
        df[accper_col] = pd.to_datetime(df[accper_col], errors="coerce")
        df = df[df[accper_col].notna()].copy()
        df = df[df[accper_col].dt.month.isin([3, 6, 9, 12])].copy()

    return df


def read_value() -> pd.DataFrame:
    return _read_csv(
        DATA_DIR / "FI_T10.csv",
        dtype={
            "Stkcd": "string",
        },
    )


def read_school() -> pd.DataFrame:
    if not SCHOOL_PATH.exists():
        return pd.DataFrame()

    try:
        df = pd.read_excel(SCHOOL_PATH)
        if "Province" in df.columns:
            df = df[df["Province"].astype("string") != "省份名称"].copy()
        for col in ["Proacade", "Citacade", "Regacade"]:
            if col in df.columns:
                df[col] = pd.to_numeric(df[col], errors="coerce")
        return df
    except Exception as exc:  # pragma: no cover
        print(f"[warn] read_school failed: {exc}")
        return pd.DataFrame()


def read_gdp() -> pd.DataFrame:
    if not GDP_PATH.exists():
        return pd.DataFrame()

    return _read_csv(
        GDP_PATH,
        dtype={
            "Ctnm_id": "string",
        },
    )


def read_rdls() -> pd.DataFrame:
    if not RDLS_PATH.exists():
        return pd.DataFrame()

    try:
        df = pd.read_excel(RDLS_PATH)
        if "Code" in df.columns:
            df["Code"] = df["Code"].astype("string")
        if "Rdls" in df.columns:
            df["Rdls"] = pd.to_numeric(df["Rdls"], errors="coerce")
        return df
    except Exception as exc:  # pragma: no cover
        print(f"[warn] read_rdls failed: {exc}")
        return pd.DataFrame()


def read_guba() -> pd.DataFrame:
    if not GUBA_MONTHLY_PATH.exists():
        print(
            "[guba] monthly csv not found. "
            "Run `python read_guba.py` to build data/GUBA/guba_monthly_avg.csv first."
        )
        return pd.DataFrame()

    return _read_csv(
        GUBA_MONTHLY_PATH,
        dtype={
            "Scode": "string",
        },
    )


def read_company_city_map() -> tuple[pd.DataFrame, pd.DataFrame]:
    usecols = ["Symbol", "EndDate", "CITYCODE", "CITY", "PROVINCE"]
    raw = pd.read_csv(
        COMPANY_PATH,
        usecols=usecols,
        dtype={
            "Symbol": "string",
            "CITYCODE": "string",
            "CITY": "string",
            "PROVINCE": "string",
        },
        engine="python",
        on_bad_lines="skip",
    )

    raw["EndDate"] = pd.to_datetime(raw["EndDate"], errors="coerce")
    raw["Symbol"] = raw["Symbol"].astype("string").str.strip()
    raw["CITYCODE"] = raw["CITYCODE"].astype("string").str.strip()
    raw["CITY"] = raw["CITY"].astype("string").str.strip()
    raw["PROVINCE"] = raw["PROVINCE"].astype("string").str.strip()
    raw["CITYCODE4"] = _citycode_to_4(raw["CITYCODE"])

    clean = raw[
        raw["EndDate"].notna()
        & raw["Symbol"].str.fullmatch(r"\d{6}", na=False)
        & raw["CITYCODE4"].notna()
    ].copy()
    clean["Stkcd"] = clean["Symbol"].str.zfill(6)
    clean["CITYCODE"] = clean["CITYCODE4"]

    latest_city_by_firm = (
        clean.sort_values("EndDate")
        .drop_duplicates(subset=["Stkcd"], keep="last")
        .loc[:, ["Stkcd", "CITYCODE", "CITY", "PROVINCE"]]
    )

    city_name_map = (
        clean.dropna(subset=["PROVINCE", "CITY", "CITYCODE"])
        .groupby(["PROVINCE", "CITY", "CITYCODE"], as_index=False)
        .size()
        .sort_values("size", ascending=False)
        .drop_duplicates(subset=["PROVINCE", "CITY"], keep="first")
        .loc[:, ["PROVINCE", "CITY", "CITYCODE"]]
    )

    return latest_city_by_firm, city_name_map


def build_gdp_city() -> pd.DataFrame:
    gdp = read_gdp()
    if gdp.empty:
        return pd.DataFrame(
            columns=["CITYCODE", "year", "log_city_gdp", "log_city_pop"]
        )

    gdp["Sgnyea"] = pd.to_numeric(gdp.get("Sgnyea"), errors="coerce")
    gdp["CITYCODE"] = _citycode_to_4(gdp.get("Ctnm_id"))
    gdp["Gdpct01"] = pd.to_numeric(gdp.get("Gdpct01"), errors="coerce")
    gdp["GDP_PerCapita"] = pd.to_numeric(gdp.get("GDP_PerCapita"), errors="coerce")

    gdp = gdp.dropna(subset=["Sgnyea", "CITYCODE", "Gdpct01", "GDP_PerCapita"])
    gdp = gdp[(gdp["Gdpct01"] > 0) & (gdp["GDP_PerCapita"] > 0)].copy()
    if gdp.empty:
        return pd.DataFrame(
            columns=["CITYCODE", "year", "log_city_gdp", "log_city_pop"]
        )

    gdp["year"] = gdp["Sgnyea"].astype("Int64")
    gdp["log_city_gdp"] = np.log(gdp["Gdpct01"])
    gdp["log_city_pop"] = np.log(gdp["Gdpct01"] / gdp["GDP_PerCapita"])

    return gdp.groupby(["CITYCODE", "year"], as_index=False)[
        ["log_city_gdp", "log_city_pop"]
    ].mean()


def build_rdls_city() -> pd.DataFrame:
    rdls = read_rdls()
    if rdls.empty:
        return pd.DataFrame(columns=["CITYCODE", "IV_Rdls"])

    rdls["CITYCODE"] = _citycode_to_4(rdls.get("Code"))
    rdls["IV_Rdls"] = pd.to_numeric(rdls.get("Rdls"), errors="coerce")
    rdls = rdls.dropna(subset=["CITYCODE", "IV_Rdls"])
    if rdls.empty:
        return pd.DataFrame(columns=["CITYCODE", "IV_Rdls"])

    return rdls.groupby("CITYCODE", as_index=False)["IV_Rdls"].mean()


def load_panel_sources(
    typrep: str = "A", quarter_only: bool = True
) -> dict[str, pd.DataFrame]:
    company_city, city_name_map = read_company_city_map()
    return {
        "value": read_value(),
        "control": read_control(typrep=typrep, quarter_only=quarter_only),
        "scenic": read_5a(),
        "school": read_school(),
        "guba": read_guba(),
        "company_city": company_city,
        "city_name_map": city_name_map,
        "gdp_city": build_gdp_city(),
        "rdls_city": build_rdls_city(),
    }


def profile_quarter_frequency(df: pd.DataFrame, date_col: str, title: str) -> None:
    if date_col not in df.columns:
        print(f"[{title}] missing date column: {date_col}")
        return

    date_series = pd.to_datetime(df[date_col], errors="coerce").dropna()
    if date_series.empty:
        print(f"[{title}] no valid dates in {date_col}")
        return

    month_values = sorted(date_series.dt.month.dropna().unique().tolist())
    year_min = int(date_series.dt.year.min())
    year_max = int(date_series.dt.year.max())
    quarter_n = int(date_series.dt.to_period("Q").nunique())
    is_quarterly = set(month_values).issubset({3, 6, 9, 12})

    print(f"[{title}] {date_col} years: {year_min} -> {year_max}")
    print(f"[{title}] months in data: {month_values}")
    print(f"[{title}] unique quarter points: {quarter_n}")
    print(f"[{title}] quarterly frequency check: {is_quarterly}")


def profile_dataframe(name: str, df: pd.DataFrame, head_rows: int = 3) -> None:
    print(f"\n===== {name} =====")
    print(f"shape: {df.shape}")
    print(f"columns ({len(df.columns)}): {list(df.columns)}")
    if not df.empty:
        print(df.head(head_rows))


def profile_5a(df_5a: pd.DataFrame) -> None:
    grade_col = "ScenicSpotGrade"
    year_col = "GradeYear"
    sgn_year_col = "SgnYear"
    lon_col = "Longitude"
    lat_col = "Latitude"

    if grade_col not in df_5a.columns:
        return

    df5 = df_5a[df_5a[grade_col].astype("string") == "5A"].copy()
    print(f"[5A] 5A rows: {len(df5)}")

    if df5.empty:
        return

    for col in [year_col, sgn_year_col]:
        if col in df5.columns:
            years = pd.to_numeric(df5[col], errors="coerce").dropna()
            if not years.empty:
                print(f"[5A] {col} range: {int(years.min())} -> {int(years.max())}")

    if lon_col in df5.columns and lat_col in df5.columns:
        lon = pd.to_numeric(df5[lon_col], errors="coerce")
        lat = pd.to_numeric(df5[lat_col], errors="coerce")
        valid_geo = int((lon.notna() & lat.notna()).sum())
        print(f"[5A] rows with valid lon/lat: {valid_geo}/{len(df5)}")


def check_company_geo_columns(df_company: pd.DataFrame) -> None:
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
