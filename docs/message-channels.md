# 币安广场 / 聊天消息订阅调研

日期：2026-10-25  
结论：**没有可长期依赖的官方“广场/聊天”只读 API**。目前唯一可稳定验证的币安原生消息通道是 **官方公告**。

## 1. 官方 API 现状

- 币安开发者文档公开的是现货、USDⓈ-M 合约、COIN-M、钱包、子账户等交易/账户接口：  
  https://developers.binance.com/docs/
- 文档中没有 Binance Square（广场）或 Binance Chat（聊天）的公开只读接口。
- 公告接口是网页 BAPI，不在正式 API 文档中，但公开可用。

## 2. Binance Square（广场）

- 网页：https://www.binance.com/en/square
- 无官方公开 API；常见 `/bapi/composite/v1/public/square/...` 路径实测返回 404。
- 网页本身对自动化请求返回 202/空内容，存在反爬。
- 非官方抓取需要浏览器会话/ Cookie，易失效，也可能违反币安使用条款；不建议放进常驻桌面 app。

## 3. Binance Chat（聊天）

- 聊天在币安 App 内，依赖登录态、私钥/会话与实时 WebSocket。
- 没有公开的只读 API；集成需要保存用户会话或 Cookie，安全风险高。
- 不建议在只读行情工具中保存币安登录态。

## 4. 可用的币安原生通道：官方公告

### REST（已实测）

```
GET https://www.binance.com/bapi/composite/v1/public/cms/article/list/query?type=1&pageNo=1&pageSize=40
Headers: lang: zh-CN
```

- 返回分类：上新、最新公告、活动、下架、维护、API 更新、空投。
- `lang: zh-CN` 可返回中文标题；不加则是英文。
- 无需密钥、只读；适合做“公告/上新/下架”提醒。
- 实测本机通过 `curl -x http://127.0.0.1:7897` 返回 200。

### Announcements WebSocket

币安公告里已出现：

> Introducing Binance Announcements WebSocket: Subscribe to Get Real-Time Updates and Promotions  
> https://www.binance.com/en/support/announcement/detail/a72645c63e4a4062b77db52b86fef1bb

说明官方提供公告实时推送；具体订阅地址需要以币安文档/公告正文为准。它仍然是“公告”，不是广场/聊天。

## 5. 为什么没有直接做进 2.5

- app 内 `URLSession` 请求公告接口时，经系统代理返回 400。
- app 内 `Process + /usr/bin/curl` 在同一参数下返回 exit 0 但 0 字节；独立 Swift 脚本用同样参数正常。
- 这是网络/代理路径问题，不值得为了公告接口改坏主行情请求。
- 结论：消息中心应做成**独立、可选、可替换 provider 的模块**，不要把抓取逻辑塞进主面板。

## 6. 第三方替代

| 来源 | 方式 | 备注 |
| --- | --- | --- |
| RSSHub | 自建/公共实例，订阅 Telegram/X/部分站点 | 不是币安广场官方；路由可用性需逐个验证 |
| CryptoPanic | 官方 API，需 token | 新闻聚合，不是广场 |
| LunarCrush | 官方 API，需 key | 社交情绪，不是广场 |
| X / Twitter API | 官方 API，付费 | 可关注币安官方账号，不是广场 |
| Telegram | Bot API / RSSHub | 可订阅公开频道，不是聊天 |

## 7. 建议

1. 如果目标是“上新/下架/维护提醒”：做独立的**币安公告**消息窗，使用公告 REST，必要时加 WebSocket；先解决代理路径。
2. 如果目标是“广场情绪/聊天喊单”：不建议抓取；优先用第三方情绪 API，或让用户自备 RSS。
3. 任何方案都不要在 app 内保存币安登录 Cookie/会话。
4. 消息模块默认关闭，独立窗口，避免影响主面板性能与稳定性。

## 8. 风险

- BAPI 是网页接口，不是正式 API，可能变更。
- 反爬/Cloudflare 可能随时拦截。
- 非官方 Square/chat 抓取涉及账号安全与使用条款。
- 消息内容（尤其聊天）可能是喊单/诈骗，不应作为交易依据。
