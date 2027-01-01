# ArtPhoto 1.0.5 AGC 上传与提审记录

> 2027-01-01 提交 ｜ 包内 versionName `1.0.5` / versionCode `1000011` / buildVersion `1`
> 应用：ArtPhoto ｜ 包名 `com.kwin.photocraft` ｜ APP ID `6917621611187024502` ｜ 开发者 王伟（个人）

## 1. 软件包（已上传并通过合法性检测）

| 项 | 值 |
|---|---|
| 文件 | `build/outputs/release/photocraft-release-signed.app` |
| 大小 | 32,446,677 bytes（30.94 MB） |
| SHA256 | `E19F523FE43F9AF328C68F4165DB6373E478045702217281A3EF69672B7F45A3` |
| 版本 | 1.0.5（1000011） / 构建版本 1 |
| 设备 | phone、tablet、2in1 |
| 使用场景 | 测试和正式上架 |
| 上传时间 | 2027-01-01 15:39:08 |
| 合法性 | 已达标 |
| 上架自检 | 未检测 |
| 签名 | release 证书链（`verify-chain.cer` + `verify-profile.p7b`），`hap-sign-tool verify-app` 通过：`Digest verify result: true`、`verify: Verify success` |

## 2. 版本信息

- 软件版本：`photocraft-release-signed.app`（1.0.5 / 1000011 / build 1），软件包加密：不加密（沿用 1.0.4）
- 发布国家或地区：上一次选择（200 个国家或地区 + 新国家或区域，含境外分发授权）
- 应用介绍、一句话简介、截图、内容分级、隐私声明（隐私托管）、备案（单机 APP）、联系方式、全网发布、审核通过立即上架：沿用 1.0.4 已保存信息
- 新版本特性（744/1000 字）：滤镜画廊升级（Plastic Wrap、Smudge Stick、Rough Pastels、Accented Edges、Poster Edges、Grain 条纹、Lens Flare Prime 35）、11 种滤镜随机图案与 Crystallize 边界抗锯齿、更多滤镜边缘/透明/瓦片一致性对齐、PSD 可编辑样式与 Shear 智能滤镜曲线、DNG 关键字、Sharpen 3×3、Indexed Color 抖动强度、SVG 大画布测量、CMYK 覆盖瓦片跳过与画笔描边快路径、32 位浮点像素保留与透明区域串色修复

## 3. 提交状态

- 2027-01-01：上传新版本包 → 解析包成功 → 上传成功提示（合法性已达标）→ 版本选取 1.0.5（1000011）→ 选择不加密 → 填写新版本特性 744/1000 → 保存草稿成功
- 2027-01-01：提交审核（智能预检提示中选择直接提交）→ 发布信息确认（软件版本号 1.0.5(1000011)、简体中文、200 个国家或地区）→ 确认提交
- **当前状态：1.0.5 新版本 - 预审中**（预审通常 30–40 分钟，通过后自动提交审核团队）

## 4. 前置验证

- 1.0.5 同源 debug 主 HAP：`entry/build/default/outputs/default/entry-default-signed.hap`，68,793,516 bytes（65.61 MB），ArkTS error 0，零权限与 ≤70 MB 门禁 PASS，真机 BRE-AL80（`4GJBB25213005674`，API 26）全量 hypium **172 PASS / 0 失败 / 0 错误**（`verify-artifacts/hypium-20270101-r9-real.log`，taskconsuming=18691 ms）
- release 出包自检：无 requestPermissions；module.json debug=false；deviceTypes=phone,tablet,2in1；HAP 内 6 个 .so 齐全（arm64-v8a + x86_64 × libc++_shared/libentry/libphotocraft_core）；`verify-app` success
