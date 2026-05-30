from pathlib import Path

import numpy as np
import pandas as pd


DATA_DIR = Path("data")
COMPANY_PATH = DATA_DIR / "STK_LISTEDCOINFOANL.csv"
GDP_PATH = DATA_DIR / "CRE_Gdpct.csv"
GUBA_MONTHLY_PATH = DATA_DIR / "GUBA" / "guba_monthly_avg.csv"
EVA_PATH = DATA_DIR / "EVA_Co.csv"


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


def read_return() -> pd.DataFrame:
    return _read_csv(
        DATA_DIR / "TRD_Mnth.csv",
        dtype={
            "Stkcd": "string",
            "Trdmnt": "string",
        },
    )


def read_turnover() -> pd.DataFrame:
    return _read_csv(
        DATA_DIR / "LIQ_TOVER_M.csv",
        dtype={
            "Stkcd": "string",
            "Trdmnt": "string",
        },
    )


def read_gdp() -> pd.DataFrame:
    if not GDP_PATH.exists():
        return pd.DataFrame()

    return _read_csv(
        GDP_PATH,
        dtype={
            "Ctnm_id": "string",
        },
    )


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


def read_eva() -> pd.DataFrame:
    if not EVA_PATH.exists():
        return pd.DataFrame(columns=["Stkcd", "SOE"])

    eva = _read_csv(
        EVA_PATH,
        dtype={
            "Symbol": "string",
            "Ownership": "string",
        },
    )

    eva["Stkcd"] = eva["Symbol"].astype("string").str.strip().str.zfill(6)
    ownership = eva["Ownership"].astype("string").str.strip()
    is_soe = ownership.isin(
        ["国有或国有控股", "国营或国有控股"]
    ) | ownership.str.contains("国有控股", na=False)

    out = eva[["Stkcd"]].copy()
    out["SOE"] = is_soe.astype(float)
    out = out.dropna(subset=["Stkcd"]).drop_duplicates(subset=["Stkcd"], keep="last")
    return out


def read_af_forecast() -> pd.DataFrame:
    import glob
    files = glob.glob(str(DATA_DIR / "AF_Forecast*.csv"))
    dfs = []
    for f in files:
        df = _read_csv(
            Path(f),
            dtype={
                "Stkcd": "string",
                "ReportID": "string",
            },
        )
        dfs.append(df)
    if not dfs:
        return pd.DataFrame()
    return pd.concat(dfs, ignore_index=True).drop_duplicates()


def read_company_city_map() -> tuple[pd.DataFrame, pd.DataFrame]:
    raw = pd.read_csv(
        COMPANY_PATH,
        usecols=[
            "Symbol",
            "ShortName",
            "EndDate",
            "CITYCODE",
            "CITY",
            "PROVINCE",
            "IndustryCodeD",
            "MAINBUSSINESS",
        ],
        dtype={
            "Symbol": "string",
            "CITYCODE": "string",
            "CITY": "string",
            "PROVINCE": "string",
        },
        engine="python",
        on_bad_lines="skip",
    )

    raw = raw[~raw["IndustryCodeD"].str.startswith("J", na=False)]
    raw = raw[~raw["MAINBUSSINESS"].str.contains("旅游", na=False)]

    raw["EndDate"] = pd.to_datetime(raw["EndDate"], errors="coerce")
    raw["Symbol"] = raw["Symbol"].astype("string").str.strip()
    raw["ShortName"] = raw["ShortName"].astype("string").str.strip()
    raw["CITYCODE"] = raw["CITYCODE"].astype("string").str.strip()
    raw["CITY"] = raw["CITY"].astype("string").str.strip()
    raw["PROVINCE"] = raw["PROVINCE"].astype("string").str.strip()
    raw["CITYCODE4"] = _citycode_to_4(raw["CITYCODE"])
    raw["Industry"] = raw["IndustryCodeD"].str.slice(0, 1)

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
        .loc[
            :,
            ["Stkcd", "ShortName", "CITYCODE", "CITY", "PROVINCE", "Industry"],
        ]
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


def load_panel_sources(
    typrep: str = "A", quarter_only: bool = True
) -> dict[str, pd.DataFrame]:
    company_city, city_name_map = read_company_city_map()
    return {
        "value": read_value(),
        "returns": read_return(),
        "turnover": read_turnover(),
        "control": read_control(typrep=typrep, quarter_only=quarter_only),
        "scenic": read_5a(),
        "guba": read_guba(),
        "af_forecast": read_af_forecast(),
        "eva": read_eva(),
        "company_city": company_city,
        "city_name_map": city_name_map,
        "gdp_city": build_gdp_city(),
    }
