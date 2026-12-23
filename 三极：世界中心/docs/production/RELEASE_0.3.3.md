# 0.3.3 自由布局与维修：版本保存

保存日期：2026-09-22。游戏版本保持 0.3.3-freebuild，本次仅归档当前已验证的版本与更新后续计划，没有追加新的玩法改动。

## 保存内容

- 版本试玩包：builds/SanjiWorldCenter_0.3.3_freebuild_2026-09-22.exe
- 默认入口：builds/SanjiWorldCenter.exe，与版本试玩包内容一致。
- 源码归档：builds/SanjiWorldCenter_0.3.3_source_2026-09-22.zip
- 校验清单：builds/RELEASE_0.3.3_2026-09-22.json
- 上一版：builds/SanjiWorldCenter_frontier3_2026-09-21.exe（0.3.2），继续保留。

源码归档包含脚本、场景、资源、数据、测试、工具、项目配置、说明文档及后续计划；不包含 Godot 引擎、导出模板、缓存、Git 元数据、玩家存档或历史 EXE。源码可用 Godot 4.6.2 打开；重新导出需另备相应 Windows 模板。

## 当前功能与验证

普通空地不再圈定国家或地块范围；只有收租地产保留购买与归属限制。建筑、农田按实际点击位置安排，地形和已有障碍按实际占地校验。工人可右键维修受损己方建筑，或 R 后左键指定；缺工业等待补给，修满停止，携货保留。

此前完成 31 套 RTS 回归，其中自由布局与维修专项 76 项，以及两种尺寸图形界面和独立 EXE 启动验证。本次归档检查 EXE 哈希一致、ZIP 完整性和归档内文件内容。

- [完整验证记录](FREEBUILD_VALIDATION.md)
- [后续制作计划](NEXT_DEVELOPMENT_PLAN.md)
