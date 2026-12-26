# 星潮模拟交易所（模拟盘）

构建：GitHub Actions `Build unsigned IPA`，产物为未签名 IPA，用全能签签名安装。

iOS 原生 Swift + SwiftUI 加密货币模拟交易所。真实行情、虚拟资金、模拟下单。
原创名称和图标，不用任何真实交易所的名称和 Logo。没有充值、提现、转账。

## 第一批已包含

- 虚拟注册 / 登录 / 退出 / 修改密码：用户名 + 密码，不要手机号、邮箱、验证码、实名。
  账号只存 App 沙盒文件，密码加盐哈希保存，不联网上传，不用 Keychain 和 iCloud，
  关闭系统备份，卸载重装没有任何记录。保持登录，不同账号数据分开。
  登录页固定提示「虚拟账号，请勿使用其他平台的真实密码」。
- 真实行情，只用币安公开接口，不用 API Key，不用自建服务器，不用假数据：
  - WebSocket `wss://data-stream.binance.vision`：全市场 miniTicker、详情 depth20、aggTrade
  - 历史 K 线 `https://data-api.binance.vision/api/v3/klines`
  - 界面每 1 秒刷新，K 线最后一根随最新价跳动
  - 断线自动重连并提示，回到前台立即重连
- 首页：总资产、今日盈亏、热门币、涨跌榜
- 行情：搜索、自选、排序、迷你走势图
- 详情：K 线（1m/15m/1h/4h/1d，缩放、十字光标、MA7/MA25、成交量）、盘口、最新成交
- 现货：市价（按盘口成交）、限价、止盈、止损、百分比滑块；
  挂单冻结资金/币，余额不足不能下单；价格触及才成交；
  重新打开时按离线期间 K 线补算成交
- 订单：当前委托（可撤单）、历史委托、成交记录
- 资产：余额、持仓、盈亏、盈亏曲线
- 设置：深浅色、红涨绿跌切换、现货手续费率、改密码、重置账户
- 每个新账号 10,000 USDT 虚拟资金，现货手续费默认 0.1%
- UI：深色专业交易所风；iOS 26+ 用系统液态玻璃（glassEffect / GlassEffectContainer 风格、
  原生 TabView），低版本用 Material 毛玻璃；价格数字滚动加闪色，下单震动反馈
- 登录页、首页、资产页固定显示「模拟盘」

## 第二批待做（能安装运行后）

- 合约界面：开多/开空、1–100 倍杠杆滑块、全仓/逐仓、止盈止损
- 合约公式已写进 `App/TradingEngine.swift` 并有单元测试覆盖 1 / 50 / 100 倍：
  仓位价值 = 保证金 × 杠杆；数量 = 仓位价值 ÷ 开仓价；
  多单盈亏 = (现价 − 开仓价) × 数量，空单相反；收益率 = 盈亏 ÷ 保证金；
  逐仓多单强平价 = 开仓价 × (1 − 1/杠杆) ÷ (1 − 0.004)；
  逐仓空单强平价 = 开仓价 × (1 + 1/杠杆) ÷ (1 + 0.004)；
  全仓按总权益和维持保证金（仓位价值 × 0.4%）判断；
  合约手续费为仓位价值的 0.05%，开平各收一次。
  第二批用现货价作标记价、按每笔 aggTrade 判断强平、离线 K 线补算强平。

## 编译未签名 IPA（GitHub Actions，macOS）

本机是 Linux、没有 Xcode，所以用 GitHub 的 macOS 机器打包：

1. 在 GitHub 新建一个仓库（公开仓库 Actions 免费），名字随便，比如 `simtrade`。
2. 把本目录所有文件传到仓库根目录（网页上 Add file → Upload files，
   注意 `.github/workflows/build-ipa.yml` 这个隐藏目录也要传上去；
   网页上传不方便时用 GitHub Desktop 或 git 命令）。
3. 打开仓库的 Actions 页，点 `Build unsigned IPA` → `Run workflow`。
4. 等它跑完（绿勾），点进这次运行，底部 Artifacts 下载 `SimTrade-unsigned-ipa`。
5. 解压得到 `SimTrade-unsigned.ipa`，传到 iPhone，用全能签以你的证书签名安装。
6. 如果 Actions 报错，把报错截图发回来，按报错改代码再跑。

要求：Xcode 26 或更新（workflow 用 macos-26 机器），最低 iOS 17。
