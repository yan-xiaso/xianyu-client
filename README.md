# XianYuClient — A 阶段客户端骨架

这是**实际 MOD 客户端**的骨架，不是 LicenseDemo 测试 App：

- 载入游戏后显示悬浮 `DMG` 按钮
- 未授权 → 卡密兑换 / 游客体验
- 已授权 → 物品面板
- `IL2CPPBridge` 负责调用 Unity IL2CPP 的 `UIGameManager`

**当前是骨架，不能直接当成品卖**：`AddAllData` 的真实签名还需要在设备上确认。

## 目录

```
Makefile                       Theos 动态库
control                        deb 元数据
Sources/XianYuMain.m           入口、悬浮按钮、授权门控
Sources/XYZActivationViewController.m  卡密兑换 / 游客
Sources/DMGPanelController.m   物品面板
Sources/IL2CPPBridge.m         IL2CPP 调用 + 诊断
Sources/XYZLicenseManager.m    离线授权（来自 mod_license_kit）
Sources/XYZLicensePublicKey.h  公钥（与 xianyu_b/keys 对应）
.github/workflows/build-theos.yml
```

## 编译（没有 Mac）

1. 新建 GitHub 仓库，**只上传 `xianyu_client` 目录里的内容**（仓库根目录要能看到 `.github/`）。
2. Actions → `Build XianYuClient dylib` → Run workflow。
3. 下载 artifact `XianYuClient-dylib`，里面是 `XianYuClient.dylib`。

CI 直接用 Xcode 自带的 iPhoneOS SDK 编译（`xcrun --sdk iphoneos clang`），不依赖 Theos；`Makefile` 只用于本地越狱打包。

## 注入 / 安装

- **非越狱 IPA**：用你的签名工具把 `XianYuClient.dylib` 注入游戏 IPA（添加 LC_LOAD_DYLIB），再重签安装。
- **越狱设备**：直接安装 `.deb`。

App ID 必须与服务端一致：默认 `com.joym.legendhero.xianyu`。
如果换产品，改 `Sources/XYZLicenseManager.m` 顶部的 `kXYZLicenseAppID`，并同步服务端 `APP_ID`。

## 首次运行

1. 游戏启动几秒后出现 `DMG` 悬浮按钮。
2. 点按钮：
   - 已有 license → 物品面板
   - 游客 3 天内 → 物品面板
   - 否则 → 授权页（服务器地址默认 `https://xianyu.onxiou.cn`，可改）
3. 输入卡密 → 兑换 → 本地验签 → Keychain 保存。

## IL2CPP 桥（关键未完成项）

`IL2CPPBridge` 通过 `dlsym(RTLD_DEFAULT, "il2cpp_*")` 解析 UnityFramework 导出的 IL2CPP API，然后：

- 找 `UIGameManager` 类
- 找 `AddAllData` / `AddData` 方法（尝试 2～5 个 int 参数）
- 静态方法才调用；非静态会返回错误

面板右上角 **诊断** 会列出 `UIGameManager` 的方法名和 flags。请在真机上：

1. 打开诊断，确认 `AddAllData` 是否存在、参数个数、是否 static。
2. 按实际签名修改 `IL2CPPBridge.m` 里的 `methodNames` / `argCounts` / 参数类型。
3. 再测发放，确认游戏内到账。

> 原 XianYu_Items 里能看到 `AddAllData`、`UIGameManager`、`OUTPUTTYPE` 等字符串，但静态分析拿不到参数类型；必须设备上验证。

## 已知限制

- 物品表只放了前 12 个常用项，完整表需要从 `XianYu_Items` 的 32KB 字符串里补。
- 没有批量发放 UI、没有搜索。
- 没有反检测/Guard；不要照搬原 MOD 的 Guard。
- `PS. 游客` 白名单目前只有 `itemgrant`，批量功能要 license 的 `features` 包含 `batch`。

## 下一步

1. GitHub 编译出 dylib。
2. 注入游戏、签名安装。
3. 跑诊断，确认 `AddAllData` 签名。
4. 补物品表 + 批量 UI。
5. 用生产密钥重新编译（替换 `XYZLicensePublicKey.h`）。
