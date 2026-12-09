# Halo

<p align="center"><img src="assets/icon-1024.png" width="128" alt="Halo 图标"></p>

一个 iPhone / Mac 听歌应用：多个音乐平台装进一个应用里。登录哪个平台，就看到哪个平台的样子——推荐、榜单、精选、搜索都跟着账号走，不用在几个应用之间来回切。

![iOS 16+](https://img.shields.io/badge/iOS-16.0%2B-black)
![Version](https://img.shields.io/badge/version-0.1.0-blue)
![License](https://img.shields.io/badge/license-LGPL--3.0-blue)

## 免责声明

**本应用仅供学习和个人使用。**

- 本应用不提供任何音乐内容，不托管、不分发、不缓存任何受版权保护的音频文件。
- 所有音乐数据、封面、歌词与权利属于各自的平台（网易云音乐、QQ 音乐、酷狗音乐、汽水音乐、波点音乐）与权利人。
- 本应用不绕过任何平台的付费墙：灰色歌曲、VIP / 会员专享歌曲无法播放；只有用户自己的账号本来就有权限的免费歌曲才能播放。
- 本应用不提供解锁、破解、第三方音源或任何形式的付费内容绕过，也不内置任何平台的密钥或签名服务。
- 使用本应用即表示你同意遵守各音乐平台的服务条款与所在地的著作权法。

## 能做什么

- **本地音乐**：播放手机里的本地音频文件。
- **登录自己的账号**：扫码登录网易 / QQ / 酷狗 / 汽水 / 波点，播自己账号里免费的歌、自己的收藏与歌单。
- **搜索、歌单、歌词、排行榜**：展示功能正常可用，只展示，不绕过付费。
- **播放器**：大封面、三页滑动、歌词、横屏播放、队列、音质切换、最近播放、智能歌单。
- **下载**：仅支持曲目所属平台官方提供的下载；没有官方下载途径的歌曲不提供下载按钮。

## 不能做什么

- 灰色歌曲、VIP 歌、会员专享歌：**播不了，也下不了**。
- 没有解锁回落、没有自定义音源、没有第三方脚本执行。
- 没有写死的平台密钥：网易 EAPI 与汽水签名都需要用户自己在设置里填写（见下）。

## 服务密钥（用户自填）

本应用不自带任何平台密钥或签名服务。以下两项在「设置 → 通用 → 服务密钥」里填写，不填则对应平台的功能不可用：

- **网易 EAPI 密钥**：网易登录、播放地址与账号功能需要 EAPI 签名。这个密钥不是个人向网易申请的，是网易客户端内置的接口加密密钥，所有人都用同一个，从网易官方客户端里逆向出来的。原项目 [NeteaseCloudMusicApi](https://github.com/Binaryify/NeteaseCloudMusicApi) 已于 2024 年 4 月被作者归档，里面的密钥已被清理。去其他还在维护的同类项目里找，搜 `eapiKey` 就能找到，例如 Go 包文档页 [pkg.go.dev/github.com/faintspectr/mxget/pkg/provider/netease](https://pkg.go.dev/github.com/faintspectr/mxget/pkg/provider/netease) 的常量表里就有。
- **汽水签名服务地址 + Token**：汽水搜索、播放与收藏需要签名服务。需要自己搭建一个汽水签名服务器，或者找一个公开的签名服务，把地址和 Token 填进来。没有可用的签名服务就空着，汽水平台的功能不可用，其他平台不受影响。

密钥只保存在本机，不会上传到任何地方。

## 安装

从 [Releases](https://github.com/lauranthao/Halo/releases) 下载最新版 `Halo.ipa`，用 TrollStore 或其他自签工具安装。

要求：iOS 16.0+。

## 从源码构建

```sh
xcodebuild -project Halo.xcodeproj -scheme Halo -destination 'platform=iOS Simulator,name=iPhone 16'
```

单元测试：

```sh
xcodebuild test -project Halo.xcodeproj -scheme Halo -destination 'platform=iOS Simulator,name=iPhone 16'
```

## 开源许可

本项目按 [GNU Lesser General Public License v3.0](LICENSE) 分发。

本应用使用或参考的开源项目与第三方服务见 [ThirdPartyNotices](ThirdPartyNotices/README.md)，各来源文件的许可证以该目录的说明为准。

## 反馈

问题与建议请到 [Issues](https://github.com/lauranthao/Halo/issues) 提交。
