# 5A 与收益率研究项目

本项目用于整理上市公司、城市旅游资源与市场表现相关数据，并导出可供 Stata 回归分析使用的面板数据。

## 项目内容

- `read_data.py`：读取和清洗原始 CSV 数据。
- `read_guba.py`：将股吧日度 Excel 数据聚合为月度平均值。
- `construct.py`：构造季度面板、处理变量与控制变量。
- `export.py`：导出 `data/panel_for_stata.csv`。
- `analysis/`：Stata 分析脚本。
- `regression.do`：顺序执行 `analysis/` 下的回归脚本。

## 环境要求

- Python 3.13 及以上
- Stata（运行 `.do` 文件时需要）

Python 依赖已写入 `pyproject.toml`，主要包括：

- `pandas`
- `numpy`
- `polars`
- `pyarrow`
- `fastexcel`

## 数据准备

项目默认从 `data/` 目录读取原始数据。当前代码会使用到的主要文件包括：

- `FI_T10.csv`
- `FS_Combas.csv`
- `TRD_Mnth.csv`
- `LIQ_TOVER_M.csv`
- `NSS_AScenicSpot.csv`
- `STK_LISTEDCOINFOANL.csv`
- `CRE_Gdpct.csv`（如存在）
- `EVA_Co.csv`（如存在）
- `AF_Forecast*.csv`（如存在）
- `data/GUBA/**/*.xlsx`（如需生成股吧月度数据）

## 使用方法

1. 如需先生成股吧月度数据：

```powershell
python read_guba.py
```

2. 导出 Stata 面板数据：

```powershell
python export.py
```

导出结果默认保存为：

- `data/panel_for_stata.csv`

3. 运行 Stata 分析：

```stata
do regression.do
```

## 说明

- 部分数据文件为可选输入；缺失时，相关变量会留空或使用默认处理。
- 项目假定原始数据已放在仓库内的 `data/` 目录，并保持现有文件命名。

## 许可证

本仓库原代码采用 `GPL-3.0-or-later` 许可证，详见根目录 [LICENSE](LICENSE)。
