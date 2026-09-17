# 项目结构说明

本项目按长期制作组织，不把原型文件直接堆在根目录。

## 主要目录

| 目录 | 用途 |
|---|---|
| `assets/art` | 棋盘、图标、卡面、国家视觉、UI 图形 |
| `assets/audio` | 音效、音乐、环境声 |
| `assets/fonts` | 字体文件 |
| `data` | 游戏数值配置表 |
| `docs/design` | 策划拆分、系统设计、数值说明 |
| `docs/production` | 制作计划、目录规范、验收清单 |
| `scenes/main` | 主游戏场景 |
| `scenes/rts` | 当前默认实时战略试玩场景 |
| `scripts/rts` | 实时模拟、地图绘制与输入、操作界面；`unit_traffic.gd` 管理占位与局部绕行 |
| `scripts/rts/territory_economy.gd` | 地产升级、收入报告、封锁/占领规则与 AI 经济决策 |
| `scripts/rts/ai_commander.gd` | AI 基地回防、地产救援、军事任务分配与失地反攻 |
| `scripts/rts/fog_of_war.gd` | 双方视野与探索、建筑旧位置记忆、地籍发现及存档恢复 |
| `scripts/rts/base_defense.gd` | 固定哨塔迎敌、工人付费维修与 AI 布防/维修调度 |
| `docs/design/RTS_MILITARY_DEVELOPMENT.md` | 总部扩建、三兵种定位/数值、混编与验证边界 |
| `assets/rts` | 实时场景占位视觉资源 |
| `scripts/core` | 游戏核心逻辑 |
| `scripts/ui` | UI 和输入交互 |
| `tools` | 数据校验、模拟器、批处理工具 |
| `tests` | 实时经济/指挥/拥挤/UI 回归，以及保留的棋盘原型测试 |

## 扩展建议

- 新系统先建 `scripts/core/<system>_manager.gd`，再接 UI。
- 新数值先进入 JSON，再由 `ConfigLoader` 读取。
- 新场景按功能分目录，例如 `scenes/battle`、`scenes/menu`、`scenes/cards`。
- 当前 RTS 使用独立的 `scenes/rts` 和 `scripts/rts`；`scenes/main` 是历史棋盘入口，不再代表默认主场景。
