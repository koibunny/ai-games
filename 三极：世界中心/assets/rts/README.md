# 实时战略美术素材

本目录 SVG 为本项目手工绘制的矢量素材（统一左上光源、分层阴影与地面投影），供 R4 试玩版使用。

- 建筑：headquarters（指挥中心）、barracks（兵营）、market（市场）、tower（哨塔）。
- 单位：worker（工人）、soldier（步兵）、archer（射手）、cavalry（骑兵）、siege（投石车）、mercenary（雇佣兵）、guard（重装卫士）、raider（掠夺者）。
- 资源与环境：tree（树木）、ore（矿石）、farm（农田）。

scripts/rts/world_view.gd 通过 Godot 的 SVG 加载接口在运行时生成纹理。队伍归属由选中圈、脚下色盘、旗帜与小地图颜色表达，素材本身保持阵营中性。国家旗帜、血条、路径、河流和地图边界仍由场景绘制。

tools/sprite_sheet.gd 可将全部素材渲染成检查图（--script res://tools/sprite_sheet.gd，输出 user://sprite_sheet.png）。

这些素材不使用任何商业游戏原始资产。
