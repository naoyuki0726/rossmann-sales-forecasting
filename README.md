# Rossmann Store Sales — Multivariate Time-Series Forecasting

Rを用いた **売上 (Sales)** と **来店客数 (Customers)** の同時予測・モデル比較プロジェクトです。
ドイツのドラッグストアチェーンの公開コンペティションデータを使用し、単一店舗の売上・来店客数について、
VAR、VARX、正則化VARX (BigVAR) の性能を比較します。

> **目的**：2015年6月末までのデータから、2015年7月の営業日における売上と来店客数を、
> **途中の真の売上・来店客数を使わず**に複数ステップ先まで同時予測する。

## 研究のポイント

- **2変数の同時予測**：SalesとCustomersの相互依存を考慮。
- **外生変数の比較**：Promo、曜日ダミー (火〜土、月曜が基準)、追加実験としてSchoolHoliday。
- **ラグ選択**：VAR/VARXはAICで最大14ラグから選択。
- **正則化モデル**：BigVARのBasic VARX-Lを使用。ラグ21（変更可）、ローリングCVで正則化強度を選択。
- **スケーリング**：標準化なし、内生変数のみZスコア、全変数Zスコアを基本比較。
  IQR / MAD / Min-Max は追加実験として実行可能。スケーリングの統計量は学習データのみから推定。
- **評価指標**：テスト期間のRMSE。SalesとCustomersは単位が異なるため、RMSEは**別々に**比較する。

## 分析結果

2015年7月の27営業日を対象に、売上と来店客数の予測精度をRMSEで比較しました。RMSEは小さいほど予測精度が高いことを示します。

| モデル | Sales RMSE | Customers RMSE |
|---|---:|---:|
| VAR | 476.25 | 33.40 |
| VARX（Promo） | 395.65 | **32.91** |
| VARX（曜日） | 450.08 | 35.26 |
| VARX（Promo＋曜日） | **345.62** | 34.13 |
| BigVAR（標準化なし） | 528.13 | 51.25 |
| BigVAR（内生変数のみZ標準化） | 349.79 | 35.41 |
| BigVAR（全変数Z標準化） | 354.45 | 36.52 |

売上予測では、販促情報と曜日を外生変数として導入したVARXが最良の結果となり、VARと比較してSales RMSEが約27.4%改善しました。BigVARでは、内生変数のみをZスコア標準化した場合に、標準化なしと比べて予測精度が改善しました。

### RMSEの比較

![RMSE比較](docs/figures/rmse_comparison.png)

### VARX：売上の実測値と予測値

![VARX売上予測](docs/figures/VARX_Promo_Weekday_Sales.png)

### BigVAR：売上の実測値と予測値

![BigVAR売上予測](docs/figures/BigVAR_endog_z_p21_Sales.png)

## データと前処理

| 項目 | 内容 |
| --- | --- |
| 出典 | [Kaggle: Rossmann Store Sales](https://www.kaggle.com/competitions/rossmann-store-sales/data) |
| 使用ファイル | `train.csv`（データ本体はこのリポジトリに含めない） |
| 対象 | Store = 1, Open = 1, Sales > 0 |
| 学習期間 | 2013-01-02 〜 2015-06-30 |
| 評価期間 | 2015-07-01 〜 2015-07-31 |
| 予測対象 | Sales / Customers |
| 外生変数 | Promo / dow_2〜dow_6（任意でSchoolHoliday） |

**重要**：店舗の休業日を除いているため、予測対象は「2015年7月の全暦日」ではなく
**7月の営業日**です。休業日の売上や客数は予測対象に含めません。

また、評価時には7月の **Promo・曜日・SchoolHolidayを既知の予定情報と仮定**します。
実運用の将来予測で販促予定が未定の場合は、別途シナリオを設定する必要があります。

## ディレクトリ構成

```text
.
├── 1_preprocessing.R         # 店舗抽出、学習/評価期間分割、共通関数
├── 2_VAR_VARX.R              # VAR・VARX比較、AICラグ選択
├── 3_bigVAR.R                # BigVAR、CV、スケーリング、多期再帰予測
├── 3.2_bigVAR_holiday.R      # 追加実験: SchoolHolidayあり
├── 4_visualization.R         # 予測vs実測グラフ、RMSE比較図
├── 5_diagnostics.R           # 任意: Grangerテスト・IRF
├── 6_stationarity_check.R   # 任意: 学習期間のADF検定
├── run_all.R                 # 標準の一括実行
├── data/                     # Kaggleデータを自分で配置（Git対象外）
└── results/                  # CSV/PNG/RDSを出力（Git対象外）
```

## 実行方法

**1. R環境を用意する**（R 4.3以降を目安）

```r
install.packages(c("vars", "BigVAR", "ggplot2", "tseries"))
```

**2. データを取得する**

[Kaggle公式ページ](https://www.kaggle.com/competitions/rossmann-store-sales/data)で
利用規約を確認・同意のうえ、`train.csv` を `data/train.csv` に保存します。
または環境変数 `ROSSMANN_TRAIN_CSV` にCSVのフルパスを設定してください。
元データをGitHubにアップロードしないでください。

**3. リポジトリのルートフォルダから実行する**

```bash
Rscript run_all.R
```

RStudioの場合は、プロジェクトのルートを作業ディレクトリにして各スクリプトを順に実行してください。
必要に応じて個別実行も可能です。

```bash
Rscript 1_preprocessing.R
Rscript 2_VAR_VARX.R
Rscript 3_bigVAR.R
Rscript 4_visualization.R
Rscript 5_diagnostics.R
Rscript 6_stationarity_check.R
```

**出力例**：`results/rmse_var.csv`、`results/predictions_var.csv`、
`results/rmse_bigvar_p21.csv`、`results/figures/rmse_comparison.png`。
結果は実際にRで実行すると生成され、値はデータ・モデル設定によって変わります。

## 追加実験

環境変数でBigVARの最大ラグ・スケーリングを変更できます。例（RStudioのRコンソール）：

```r
Sys.setenv(BIGVAR_LAG = "14")
Sys.setenv(BIGVAR_SCALINGS = "none,endog_z,all_z,endog_iqr,all_iqr,endog_mad,all_mad,endog_minmax,all_minmax")
source("3_bigVAR.R", encoding = "UTF-8")
```

`BIGVAR_LAG` を `21`、`30` に変えることもできます（ラグ別に別CSVを作成）。

SchoolHolidayありの比較を行う場合：

```r
Sys.setenv(BIGVAR_LAG = "21", BIGVAR_SCALINGS = "none,endog_z,all_z")
source("3.2_bigVAR_holiday.R", encoding = "UTF-8")
```

**注意**：IQR・MADは0/1変数で尺度が0になり得るため、該当列は変換せず使用します。
追加実験の結果は、スケールの違いや共線性に注意して解釈する必要があります。
BigVARの再帰予測には、同パッケージの`VARXLagCons`による説明変数の順序を用いています。

## 評価に関する注意

- 2015年7月の**真のSales / Customersは予測ステップの入力に使わず**、RMSE計算にだけ利用。
- 7月の外生変数は既知として使用（純粋な未知将来の予測では追加前提が必要）。
- 特定店舗の営業日だけを扱うため、すべての店舗・すべての暦日に一般化できるとは限らない。
- VARXとBigVARは同一の学習・テスト期間を使用。ただしモデル構造・ラグ設定・CV法は異なる。
- Granger因果性検定は予測上の先行関係の検定で、因果効果の証明ではない。
- 本リポジトリは、**研究における分析実装とモデル比較の一部**を整理したものです。
  正式なKaggleコンペ提出用のパイプラインではありません。

## 使用技術

```r
install.packages(c("vars", "BigVAR", "ggplot2", "tseries"))
```

```r
source("run_all.R", encoding = "UTF-8")
```
## データの出典と公開範囲

Kaggleの `Rossmann Store Sales` データを利用しています。データの権利・利用条件は
コンペティションルールに従います。コードのみ公開し、元データそのものは配布しません。
