# Acrobat 离线启动器 · macOS

用 macOS 自带的沙盒启动本机已安装的 Adobe Acrobat Pro，限制这个进程直接使用 IP 网络。可以将启动器设为 PDF 默认打开方式，也可以选择登录 Mac 后在后台启动 Acrobat。

**作用范围**　只有经启动器新建的进程受到限制。直接启动 Acrobat、其他软件指定原应用路径或 Bundle ID、独立运行的后台服务都可能绕过这条路径。处理敏感文档时，请勿将本工具视为完整的网络隔离方案。

## 快速开始

需要 macOS 13 或更高版本、Xcode 命令行工具和已获授权的 Acrobat Pro。系统须提供 `/usr/bin/sandbox-exec`。默认安装位置为 `/Applications/Adobe Acrobat DC/Adobe Acrobat.app`，可执行文件为 `Contents/MacOS/AdobeAcrobat`。其他路径及 Reader 版本未验证。

如未安装开发工具，请先运行 `xcode-select --install` 并等待安装完成。然后在终端运行以下命令。已下载源码压缩包的用户可直接在解压目录里从 `make test` 开始。

```sh
git clone https://github.com/wuyf1120/acrobat-offline-launcher.git
cd acrobat-offline-launcher
make test
make install
```

安装到 `~/Applications/Acrobat 离线启动.app`，不需要管理员权限。已有同名文件时安装会停止。安装不会自动修改默认应用、登录项、系统代理或 Acrobat 本身。

1. 保存文稿并按 ⌘Q 完全退出已经运行的 Acrobat。
2. 在访达选中一个本地 PDF，右键选择「打开方式」→「Acrobat 离线启动」。若列表中没有它，请用「其他」选中刚安装的应用。
3. 若希望双击所有 PDF 都使用启动器，在访达选中 PDF，按 ⌘I，展开「打开方式」，选择启动器并点「全部更改」。

系统若询问是否允许启动器控制 Acrobat，可在「系统设置」→「隐私与安全性」→「自动化」中管理该权限。

## 可选设置

在同一个终端窗口里先设置应用路径。直接运行 `"$launcher" --help` 可查看命令。

```sh
launcher="$HOME/Applications/Acrobat 离线启动.app/Contents/MacOS/OfflinePDF"
```

### 登录后后台启动

```sh
"$launcher" --register-login-item
"$launcher" --login-item-status
```

显示 `enabled` 表示已启用。若显示 `requires approval`，请在「系统设置」→「通用」的登录项中批准。下次登录时启动器会尝试隐藏自己启动的 Acrobat，手动打开文档时再将其唤到前台。Acrobat 自己的启动画面、恢复窗口或系统授权提示仍可能短暂出现。退出 Acrobat 后启动器也会退出。

### PDF 与 Acrobat 链接

可以按需单独执行下列命令。系统可能要求确认。

```sh
"$launcher" --set-default pdf
"$launcher" --set-default acrobat
```

第二条命令适用于 `acrobat:` 链接。另支持 `acrobat2018`、`acrobat2019`、`acrobat2020` 三种参数。启动器只会接管原先由指定 Acrobat 处理的这几类链接。它不接管登录回调，也无法更改其他软件写死的启动路径。

## 工作原理与限制

- [网络规则](Sources/Guard.h) 限制沙盒中的 IP 套接字，保留 Unix 本地进程通信。系统服务、外部进程代办的请求和其他网络路径可能不受限制。macOS 已弃用 `sandbox-exec`，系统升级后请重新测试。
- [启动器](Sources/Launcher.m) 检查目标程序路径、进程归属及启动时间，按进程 ID 转交本地 `.pdf` 文件及支持的链接。如果已有其他 Acrobat 实例，先保存文档并退出该实例。启动或转交失败时不会自动改用普通模式。
- 离线运行会影响云同步、更新、登录、在线验证等功能。请使用有效授权。启动器不会修改 Acrobat 的代码签名或授权状态，不能恢复已失效的访问权限。
- `make test` 在本机建立 IPv4 和 IPv6 TCP 监听，先确认连接可达，再使用相同的沙盒规则确认连接被系统拒绝，并检查启动器的本地签名。测试不打开 Acrobat，也不发送文档。这项测试只覆盖上述两种回环连接。
- 构建使用 Objective-C 和系统框架，图标由 [DrawIcon.m](Tools/DrawIcon.m) 本地绘制。生成的应用采用本地临时签名，未做 Apple 公证。开发测试环境为 Apple Silicon、macOS 15.5。

## 恢复设置与卸载

先保存并退出 Acrobat。若启用过登录项，请先运行以下命令。

```sh
"$launcher" --unregister-login-item
```

在访达的「显示简介」中将 PDF 改回原来的阅读器并点「全部更改」。如果接管过 Acrobat 链接，可运行 `"$launcher" --use-acrobat acrobat`，将末尾参数换成之前设置过的协议名逐一恢复。最后将「Acrobat 离线启动」移到废纸篓即可。升级时也可按此流程移除旧版，再重新构建安装。

## 许可证

本项目按 [MIT 许可证](LICENSE) 发布。允许商用、修改和再分发，请保留版权和许可声明。项目独立开发，与 Adobe 无隶属关系，不包含 Adobe 软件。Adobe 和 Acrobat 商标归其各自权利人所有。
