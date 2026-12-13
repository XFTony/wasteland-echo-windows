# 荒原回响 · 足迹与回音

## 实施顺序与取舍

先校验角色在行走、转向和停步时的落脚，再将声音和地表绑定，最后把三件遗物接到原有信标状态。保留旧纸、皮革、黄铜和油灯的营地基调。没有增加任务弹窗、额外奖励、存档字段或地图碰撞物。

## 研究记录

本轮使用开发者文章、访谈、演讲简介和公开产品资料。应用栏是本作自己的设计选择。没有导入参照作品的角色、音轨或场景。

| 资料 | 观察重点 | 在本作的应用 |
|---|---|---|
| [Dead Cells 动画制作](https://www.gamedeveloper.com/production/art-design-deep-dive-using-a-3d-pipeline-for-2d-animation-in-i-dead-cells-i-) | 以三维制作管线解决二维动作生产量 | 现有巡线者保留八帧步态，其他装扮复用一套关节相位与贴图分段绘制，减少逐套重画成本 |
| [Hades 手绘角色的制作](https://www.gamedeveloper.com/art/learn-how-supergiant-brought-i-hades-i-hand-painted-characters-to-life) | 从手绘形象到可动角色的转换 | 保留肩部、头部和装备轮廓，在膝与鞋处分配步幅，脚部和装备的运动分开 |
| [Skullgirls 的有限帧动画演讲](https://gdcvault.com/play/1020575/) | 有限帧下的力量与节奏 | 每半个步幅产生一次触地，移动速度改变时不依赖显示帧数 |
| [Hyper Light Drifter](https://www.gamedeveloper.com/business/the-ultra-modern-stylings-of-hyper-light-drifter) | 远看可认的剪影和色块 | 让巡线者旧红围巾产生方向滞后，减少动态时保留静态轮廓 |
| [Gone Home 物件研究](https://www.gamedeveloper.com/design/gone-home-and-its-hidden-objects) | 给物品安排能被玩家推断的背景 | 录音带的线头、车票的票根和水壶旁的纸条各有下文 |
| [Unpacking](https://store.steampowered.com/app/1135690/) | 物品的摆放和变化能揭示生活经历 | 让同一物件在校准后出现变化，回到原处仍可观察 |
| [The Long Dark](https://store.steampowered.com/app/305620/) | 环境与独行生存的氛围 | 保留风标和空旷感，故事不盖住战斗视野 |
| [Death Road to Canada](https://store.steampowered.com/app/252610/) | 短事件与像素生存节奏 | 每张地图只讲一段短故事，玩家随时可继续行动 |
| [Unpacking 音效负责人访谈](https://www.youtube.com/watch?v=6FlXYM53we4) | 对象与动作共同影响拟音设计 | 翻页和抽签使用不同截取与速率，脚步按地表轮替 |
| [The Last of Us Part II 声音团队访谈](https://www.asoundeffect.com/the-last-of-us-part-ii-sound/) | 动作、材质和分层拟音的协作 | 选择小型样本库，叠制扣章与道砟，复用音效总线并限制密集重复 |

## 角色与脚步

按每次模拟位置差累计步态。步幅由角色资源给出，当前为 68 世界单位。起停约 0.11 秒内调整摆幅，闲置时保留轻微呼吸。默认装扮采用原步行序列与动态围巾，插画装扮在髋部以下给左右腿分段设置膝点和鞋底偏移。脚印 1.1 秒消退，砂地与铁轨接触时有少量尘粒。闪避、停步、时间倒退与大幅瞬移不补播脚步。减少动态选项关闭次级摆动和新足迹，不改变实际速度。

地表由脚下位置判定。先看轨道，然后看道路和混凝土地带，沉降区其余区域使用沙地，其余默认石地。每类四个样本轮换，两次脚步至少间隔 115 毫秒。原有 UI 合成短音保留作缺失资源时的回退。

![机械师与遗物](../screenshots/current/stride-freight_nexus.png)

## 三条环境线索

| 战区 | 从出生点找 | 校准后的视觉变化 |
|---|---|---|
| 回声旧城 | 左上方的录音带 | 卷轴转动，状态灯变色 |
| 锈轨枢纽 | 右下方的旅行箱和两张票 | 箱扣标记变色 |
| 赤砂沉降区 | 左下方的风标和水壶 | 壶侧出现水位标记 |

部署页先给出线索。遗物是场景装饰，无需拾取。行动中暂停可读到纸条，完成信标校准后纸条更新为回音。未开启信标行动时不显示暂停纸条。测试图用固定种子 728 并手动设置校准状态，截图里的计时不代表实际完成时间。

![风标和水壶](../screenshots/current/terrain-red_basin.png)
![回音](../screenshots/current/reply-echo_district.png)

## 音源与验证

16 个短音采用 24 kHz 单声道 PCM。5 组 CC0 来源列在[署名文件](../../godot/licenses/field-life.txt)，逐项文件与摘要见[音频清单](../qa/field-life-audio.json)。旧书翻页来自 yd，抽纸截取其中一段并加速。印章是 TinyWorlds 木面声与 Kenney 开关声的组合，旋钮用 Kenney 开关采样。沙地、石地取 Fantozzi 左右脚素材，道砟用 GboxMikeFozzy 明确说明的地下通道实录叠加 TinyWorlds 碎石。原作者没有说明采录方式的音效不宣称为现场实录。

原生测试覆盖三张图的出生地表、遗物与障碍间距、步态触地、停步、静音及样本长度。Windows 包另验 16 个新增音频能加载。本机 output/field-life/walk.mp4 为脚本驱动的引擎画面，关闭刷怪和音乐以便分辨足音。samples.wav 是单独试听，顺序为翻页、抽签、盖章、旋钮，然后四轮石地、沙地、铁轨。

插画腿部由原图分区驱动，未逐套重画八方向走帧。宽衣摆在极端步幅下可能有拉伸。未验收外放设备、低配机器、全套服饰或实体手柄。
