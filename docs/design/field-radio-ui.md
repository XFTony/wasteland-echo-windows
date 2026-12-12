# 荒原回响 · 电台界面审查

以玩法合入 main 的 0767b59 为基线，重新运行 Godot 4.7.2 抓取窗口。仓库早期截图里的横排首页已经过时。以下比较使用实际的竖排版本。

## 从营地里的物品出发

第一轮试做（bd9c451）用深蓝矩形和亮边替换了材质。玩家反馈指出，各个页面都像同一种发光面板。复查发现，升级原画里的皮带、铜扣、帆布和磨损纸页本身就在区分物品。现在恢复六套原生卡框和各自的图文区域，沿用营地菜单、布面按钮、旋钮、战地手册和原有暂停、设置、结算风格。

| 接力原版 | 本轮纸签 |
|---|---|
| ![旧接力](../screenshots/current/before-draft.png) | ![纸签](../screenshots/current/relay-draft.png) |

- 副武器和芯片整张可点。选中时用回形针、朱红签条和勾记确认焦点，未选时保留纸面。鼠标移入另一张卡时避免同时出现两个勾。
- 三个战区的剪影改成夹在部署页上的旧照片。旧城看广播塔，枢纽看吊车，赤砂看岩台。照片只传达地点特征，实际路线以战局为准。
- 远处的交易站显示在暗色布面上，进入交互范围才换成浅色纸条。保留原本的按键提示和操作后果。
- 背包删除压在横线上的冗余说明，提高空槽和服饰文字对比。按真实字体宽度缩排。42 张升级图有 13 张在透明行之后残留下一排像素，显示时只取本批单主体图的第一段，原文件不变。

![战区](../screenshots/current/echo-district.png)
![改造](../screenshots/current/upgrade-cards.png)
![战地交易](../screenshots/current/market.png)

## 同类作品的参考范围

参考[元气骑士大厅](https://www.ghzs.com/yqqs/1131)里的场景线索、[土豆兄弟商店](https://www.metabrotato.com/blog/brotato-farmer-build-the-ultimate-guide)的横向比较、[深岩银河：幸存者](https://steamcommunity.com/sharedfiles/filedetails/?id=3160856545)的升级信息和[哈迪斯 II](https://www.noobfeed.com/reviews/hades-ii-review-pc)对收益与代价的并列呈现。保留自己的材质、构图与角色。截图比较无法证明留存效果。

## 纸签版本 2ab2b5e 的复测

后续商栈、行装和图鉴设计见[营地整备](camp-kit.md)。

小窗部分商品说明仍有省略。

在 godot 项目中以 --script 运行以下入口，在 -- 后传入 --qa-smoke 和对应参数。统一使用隔离的 APPDATA。图形测试使用 NVIDIA RTX 4060 Laptop，键鼠与手柄事件由程序注入。

| 入口 | 参数 | 通过检查数 |
|---|---|---|
| tests/ui_interaction_test.gd | --qa-front-end-visual --qa-ui-visual | 238 |
| tests/weapon_relay_test.gd | --qa-relay-visual | 513 |
| tests/builds_market_test.gd | --qa-builds-visual | 71 |
| tests/field_operation_test.gd | --qa-operation-visual | 125 |

升级卡窗口测试覆盖 640×360 至 2560×1440，接力另查 960×540、120% 字号。未覆盖所有页面在 640×360 下的组合，也未做实体手柄和不同系统 DPI 验收。玩家测试建议记录首次找到商栈用时、误点未激活交易站次数和第一次接力选择耗时，避免单凭审美判断效果。
