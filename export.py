from pathlib import Path

from construct import build_panel_data


def main() -> None:
    out_path = Path("data") / "panel_for_stata.csv"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    panel = build_panel_data()
    panel.to_csv(out_path, index=False, encoding="utf-8-sig")

    print(f"saved: {out_path}")
    print(f"shape: {panel.shape}")
    print(
        f"firms: {panel['Stkcd'].nunique()}, "
        f"cities: {panel['CITYCODE'].nunique()}, "
        f"quarters: {panel['Accper'].nunique()}"
    )


if __name__ == "__main__":
    main()
