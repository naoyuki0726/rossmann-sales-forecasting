# Create RMSE summary + Actual-versus-Forecast figures from saved CSV outputs.
# This script does NOT rely on objects left in an interactive R session.
if (!requireNamespace("ggplot2", quietly = TRUE)) {
  stop("Install ggplot2: install.packages('ggplot2')")
}
project_dir <- normalizePath(Sys.getenv("ROSSMANN_PROJECT_DIR", "."),
                             mustWork = TRUE)
results_dir <- file.path(project_dir, "results")
figures_dir <- file.path(results_dir, "figures")
dir.create(figures_dir, recursive = TRUE, showWarnings = FALSE)
files <- list.files(results_dir,
                    pattern = "^predictions_(var|bigvar_.*)\\.csv$",
                    full.names = TRUE)
if (!length(files)) stop("No predictions_*.csv found. Run models first.")
all_pred <- do.call(rbind, lapply(files, function(path) {
  df <- utils::read.csv(path, stringsAsFactors = FALSE)
  df$Date <- as.Date(df$Date)
  df
}))
rownames(all_pred) <- NULL
if (anyDuplicated(all_pred[, c("Model", "Date")])) {
  stop("Duplicated model/date rows in prediction files")
}

models <- unique(all_pred$Model)
metrics <- list()
for (model in models) {
  z <- subset(all_pred, Model == model)
  metrics[[model]] <- data.frame(
    Model = model,
    Sales_RMSE = sqrt(mean((z$Actual_Sales - z$Forecast_Sales)^2)),
    Customers_RMSE = sqrt(mean((z$Actual_Customers - z$Forecast_Customers)^2))
  )
}
scores <- do.call(rbind, metrics)
rownames(scores) <- NULL
utils::write.csv(scores, file.path(results_dir, "rmse_combined.csv"), row.names = FALSE)

# One chart per target and model; line styles distinguish actual from forecasts.
for (model in models) {
  z <- subset(all_pred, Model == model)
  for (target in c("Sales", "Customers")) {
    lines_df <- rbind(
      data.frame(Date = z$Date, Value = z[[paste0("Actual_", target)]],
                 Series = "Actual"),
      data.frame(Date = z$Date, Value = z[[paste0("Forecast_", target)]],
                 Series = "Forecast")
    )
    p <- ggplot2::ggplot(lines_df,
                         ggplot2::aes(x = Date, y = Value,
                                      color = Series, linetype = Series)) +
      ggplot2::geom_line(linewidth = 0.9) +
      ggplot2::scale_color_manual(values = c(Actual = "#222222",
                                              Forecast = "#2168AC")) +
      ggplot2::scale_linetype_manual(values = c(Actual = "solid",
                                                 Forecast = "dashed")) +
      ggplot2::labs(title = paste(model, "-", target), x = "Date",
                    y = target, color = NULL, linetype = NULL) +
      ggplot2::theme_minimal(base_size = 12) +
      ggplot2::theme(legend.position = "bottom")
    ggplot2::ggsave(file.path(figures_dir, paste0(model, "_", target, ".png")),
                    plot = p, width = 9, height = 4.8, dpi = 160)
  }
}

scores_long <- rbind(
  data.frame(Model = scores$Model, Target = "Sales", RMSE = scores$Sales_RMSE),
  data.frame(Model = scores$Model, Target = "Customers", RMSE = scores$Customers_RMSE)
)
comparison <- ggplot2::ggplot(scores_long,
                              ggplot2::aes(x = reorder(Model, RMSE), y = RMSE)) +
  ggplot2::geom_col(fill = "#2168AC", width = 0.7) +
  ggplot2::coord_flip() +
  ggplot2::facet_wrap(~ Target, scales = "free_x") +
  ggplot2::labs(title = "RMSE comparison (July 2015, Store 1)",
                x = NULL, y = "RMSE") +
  ggplot2::theme_minimal(base_size = 11)
ggplot2::ggsave(file.path(figures_dir, "rmse_comparison.png"),
                plot = comparison, width = 11, height = max(5, 0.4 * length(models) + 3),
                dpi = 160)
cat("Saved", length(models) * 2 + 1, "figures and the combined RMSE table.\n")
