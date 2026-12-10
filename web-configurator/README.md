# Vibe Remote WebHID 网页改键器

零安装、零构建步骤（`< 30 KB` 纯原生 HTML/CSS/ES Module），适用于 **Windows / Linux / macOS** 的 Chrome / Edge 浏览器，可直接部署至 GitHub Pages，通过 WebHID（`VID 0x303A / PID 0x8201, 0x8202 / UsagePage 0xFF00 / ReportID 0x56`）实时读写 Vibe Remote 硬件 NVS 配置。

## 本地运行
WebHID 需要 `localhost` 或 `https://` 安全上下文，任选静态文件服务器即可启动：

```bash
python3 -m http.server 8080 --directory web-configurator
# 打开 http://localhost:8080
```
