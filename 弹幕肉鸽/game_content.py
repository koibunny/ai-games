# -*- coding: utf-8 -*-
"""卡牌内容与客户端共用的规则。"""
DEFAULT_CARDS = [
    # ---------- 弹幕类（核心爽点：并联枪口，一发一排） ----------
    {"id": "multishot", "name": "分裂弹幕", "icon": "✳", "rarity": "legendary", "max": 4,
     "desc": "并联枪口 ×2（2→4→8→16→32），一发就是一堵墙", "tags": ["弹幕"]},
    {"id": "wide", "name": "并列扩容", "icon": "▤", "rarity": "epic", "max": 5,
     "desc": "并联枪口 +2（并联总量有上限 32，叠满就不再涨）", "tags": ["弹幕"]},
    {"id": "fan", "name": "扇形弹幕", "icon": "◺", "rarity": "rare", "max": 12,
     "desc": "增加一层对称扇形弹，每层 7 发，上限 12 层", "tags": ["弹幕"]},
    {"id": "torrent", "name": "弹幕洪流", "icon": "🌊", "rarity": "legendary", "max": 2,
     "desc": "并联枪口 ×2.5（神装卡，屏幕会被自己填满）", "tags": ["弹幕"]},
    {"id": "side", "name": "侧向齐射", "icon": "⋔", "rarity": "common", "max": 4,
     "desc": "追加左右各 1 路斜射（±22°），覆盖更广", "tags": ["弹幕"]},
    {"id": "backshot", "name": "尾部炮塔", "icon": "⇓", "rarity": "rare", "max": 3,
     "desc": "追加 1 路向后射击，前后夹击", "tags": ["弹幕"]},
    {"id": "pierce", "name": "穿甲弹", "icon": "➤", "rarity": "rare", "max": 6,
     "desc": "概率贯穿（5%×等级，封顶 30%）：触发后这一发贯穿全场，BOSS 也照穿", "tags": ["弹幕"]},
    {"id": "bounce", "name": "弹射弹", "icon": "⟳", "rarity": "rare", "max": 6,
     "desc": "首次获得即 3 次反弹，之后每次 +1（撞壁不消失）", "tags": ["弹幕"]},
    {"id": "explode", "name": "爆裂弹头", "icon": "✸", "rarity": "epic", "max": 5,
     "desc": "命中时概率引爆（4%×等级，封顶 20%）：炸不炸看脸，半径与威力随等级暴涨", "tags": ["元素"]},
    {"id": "homing", "name": "追踪弹", "icon": "◎", "rarity": "epic", "max": 6,
     "desc": "独立的追踪弹发射器：菱形制导弹自动索敌（与普通弹分离，颜色形状都不同）", "tags": ["弹幕"]},
    {"id": "guard", "name": "防御子弹", "icon": "◈", "rarity": "rare", "max": 5,
     "desc": "子弹击落敌方弹幕（双方同时泯灭）：每级一次多泯灭 1 发、范围更大。有追踪弹会自动迎击弹幕", "tags": ["弹幕"]},
    {"id": "echo", "name": "回响弹", "icon": "✺", "rarity": "rare", "max": 4,
     "desc": "击杀后炸出 2×等级 枚碎片（有冷却、碎片不再二次爆炸，不会滚雪球）", "tags": ["弹幕"]},
    {"id": "bigshot", "name": "重型弹丸", "icon": "⬢", "rarity": "common", "max": 5,
     "desc": "弹丸变大，伤害 +20%，更易命中", "tags": ["弹幕"]},
    # ---------- 元素 ----------
    {"id": "poison", "name": "毒液涂层", "icon": "☠", "rarity": "common", "max": 5,
     "desc": "中毒持续掉血，可叠 5 层，每层独立持续 4 秒；伤害随基础弹伤成长", "tags": ["元素"]},
    {"id": "shock", "name": "高压电击", "icon": "⚡", "rarity": "rare", "max": 5,
     "desc": "高几率麻痹（停火停走），并连锁电击附近敌人", "tags": ["元素"]},
    {"id": "burn", "name": "燃烧弹", "icon": "✹", "rarity": "common", "max": 5,
     "desc": "点燃持续灼烧，等级越高烧得越狠，伤害随基础弹伤成长", "tags": ["元素"]},
    {"id": "frost", "name": "冰霜弹", "icon": "❄", "rarity": "common", "max": 5,
     "desc": "命中减速，等级越高减速越强", "tags": ["元素"]},
    # ---------- 强化 ----------
    {"id": "power", "name": "高能弹药", "icon": "⬤", "rarity": "common", "max": 8,
     "desc": "子弹伤害 +40%（叠乘）", "tags": ["强化"]},
    {"id": "rapid", "name": "超频枪管", "icon": "⏩", "rarity": "common", "max": 8,
     "desc": "射速 +25%（叠乘）", "tags": ["强化"]},
    {"id": "crit", "name": "弱点解析", "icon": "✖", "rarity": "rare", "max": 6,
     "desc": "暴击率 +15%，暴击 2.5 倍伤害", "tags": ["强化"]},
    {"id": "overclock", "name": "超导核心", "icon": "⌬", "rarity": "legendary", "max": 2,
     "desc": "射速 ×1.6（神装卡，弹幕发射器；射速有下限，叠再多也不烧显卡）", "tags": ["强化"]},
    {"id": "judgement", "name": "天罚", "icon": "☄", "rarity": "legendary", "max": 3,
     "desc": "伤害 ×2（神装卡，一枪一个小朋友）", "tags": ["强化"]},
    {"id": "bloom", "name": "死亡绽放", "icon": "✺", "rarity": "legendary", "max": 3,
     "desc": "直接击杀触发范围爆炸（冷却 0.1 秒），半径随等级扩大，不递归连爆", "tags": ["元素"]},
    {"id": "laser", "name": "贯穿激光", "icon": "▮", "rarity": "epic", "max": 4,
     "desc": "向上贯穿激光：等级越高射得越快，3 级起常亮；伤害随基础弹伤成长", "tags": ["强化"]},
    {"id": "drone", "name": "僚机出击", "icon": "🛩", "rarity": "rare", "max": 4,
     "desc": "召唤 1 架僚机环绕护卫，自动开火", "tags": ["召唤"]},
    {"id": "droneguard", "name": "僚机护盾", "icon": "⛨", "rarity": "epic", "max": 4,
     "desc": "每级为一架僚机加装拦截力场，持续消除范围内敌弹；等级越高范围越大", "tags": ["召唤"]},
    {"id": "dronelaser", "name": "僚机极光", "icon": "⌇", "rarity": "legendary", "max": 4,
     "desc": "每级为一架僚机加装向前极光；先获得僚机，已拿到的等级永久保留", "tags": ["召唤"]},
    # ---------- 生存 ----------
    {"id": "speed", "name": "过载推进", "icon": "➹", "rarity": "common", "max": 5,
     "desc": "移动速度 +15%", "tags": ["生存"]},
    {"id": "heart", "name": "装甲强化", "icon": "❤", "rarity": "rare", "max": 5,
     "desc": "生命上限 +1，并立即回复 1 点", "tags": ["生存"]},
    {"id": "shield", "name": "能量护盾", "icon": "🛡", "rarity": "epic", "max": 4,
     "desc": "护盾层 +1，每 8 秒自动充能一层", "tags": ["生存"]},
    {"id": "lifesteal", "name": "汲取核心", "icon": "🩸", "rarity": "epic", "max": 4,
     "desc": "击杀有 (12%×等级) 几率回 1 点生命", "tags": ["生存"]},
    {"id": "bomb", "name": "应急炸弹", "icon": "💣", "rarity": "common", "max": 5,
     "desc": "炸弹 +1（空格清除敌弹，造成 150＋基础弹伤×12 的全场伤害）", "tags": ["生存"]},
    {"id": "supply", "name": "补给协议", "icon": "✚", "rarity": "common", "max": 4,
     "desc": "敌人掉落修复包概率 +10%", "tags": ["生存"]},
    # ---------- 诅咒 ----------
    {"id": "bloodpact", "name": "血契", "icon": "☨", "rarity": "legendary", "max": 3,
     "desc": "伤害 ×2，但生命上限 -1（高风险高回报）", "tags": ["诅咒"]},
    {"id": "tonic", "name": "强化药剂", "icon": "⚗", "rarity": "common", "max": 99,
     "desc": "伤害 +8%（通用数值通道示例卡）", "tags": ["强化"], "stat": "damage", "value": 0.08},
]

GAME_RULES = {"pierce_step": 0.05, "pierce_max": 0.30, "crit_mult": 2.5, "poison_stacks": 5, "fire_cd_min": 0.05, "parallel_cap": 32}

for _card in DEFAULT_CARDS:
    if _card["id"] == "pierce":
        _card["desc"] = f"每级增加 {GAME_RULES['pierce_step']:.0%} 贯穿概率，上限 {GAME_RULES['pierce_max']:.0%}；触发后贯穿全场"
    elif _card["id"] == "crit":
        _card["desc"] = f"暴击率 +15%，暴击造成 {GAME_RULES['crit_mult']} 倍伤害"
