# 体素夜景离线参考

所有配图和 PDF 都可从本目录打开。截图已转为 JPEG，最长边保留至 1920 像素。文末原站链接供核对出处。配合[项目布光笔记](../R22-体素夜景布光参考.md)阅读。

## 望舒客栈：按玩家走近入口的顺序看

![月光下的客栈全景](wangshu/4562887-1.jpg)

先看月亮右侧的树冠。树叶上沿接住天光，树干与下方平台则融入暗部。缩小画面仍能看到几处窗口暖光，它们给出了建筑的高度。

![步道、灯串与远处建筑](wangshu/13538600-3.jpg)

从步道看过去，灯串把视线引向右侧建筑，路面保留蓝灰色。从近处再看[正门两盏灯](wangshu/13538600-1.jpg)和[窗洞近景](wangshu/13538600-4.jpg)，对比发光灯芯、受光木面与窗外夜色的亮度。

同一组实拍的[第二视角](wangshu/13538600-2.jpg)、[室内入口](wangshu/13538600-5.jpg)和[室内仰视](wangshu/13538600-6.jpg)可检查室内外过渡。两组截图来自玩家，具体灯位、曝光与材质参数未公开。

## 植被：让很多叶块读成一团树冠

![半球环境色映射到球体与色带的计算示意](foliage/hemisphere.png)

左侧球面与右侧色带按相同高度取色。这张自制示意使用朝上法线分量决定颜色：下缘为灰绿，中部为暗青，上缘为偏蓝的天光色。对方块只用六个面方向会产生少数几个固定亮度；用叶簇法线查询色带，就能让相邻方块共享一个大尺度明暗过渡。局部灯仍可保留方块面方向。

打开本地 [Stylized Trees and Landscapes 海报（PDF）](foliage/stylized-trees.pdf)，对照首页风景图中树冠剪影、叶群和大面积阴影的形状，观察缩小后哪一层细节还读得出来。

**DreamWorks 聚合法线论文摘要。** Peterson 与 Lee 在树枝上取稀疏采样点，由距离场的负梯度构造树冠法线，再将它与叶片的几何法线混合。采样影响半径越大，得到的树形越概括。论文图 2 用三种混合比例展示从整体树冠到细碎逐叶受光的过渡。原文注明仅限个人使用、禁止再分发，此处保存中文方法摘要。

## Teardown：在同一帧里分清遮蔽、直射和表面颜色

| 离线图组 | 对照问题 |
| --- | --- |
| [遮蔽距离 12](teardown/ao_d12.jpg) / [距离 48](teardown/ao_d48.jpg) | 环境遮蔽的采样距离改变后，哪些凹角变暗？这组实验记录遮挡强弱。 |
| [软阴影](teardown/soft_shadow.jpg) / [球形光源](teardown/sphere_light.jpg) / [矩形光源](teardown/area_light.jpg) | 沿遮挡边界看半影，再看灯具附近受光面的范围。 |
| [乘入表面色前](teardown/modulate_before.jpg) / [乘入表面色后并加入自发光](teardown/modulate_after.jpg) | 在同一位置来回切图，分辨暖色来自入射光、材质还是灯具自身。 |

这些图来自 Juan Diego Montoya 的单帧分析。该帧先计算受遮挡的环境项和直射光，再合成表面色。仅从最终暖色画面不能推断发生了几次反弹。

## Minecraft：以遮挡为基准看反弹光

![Rethinking Voxels 作者展示的多次反弹光](minecraft/global-illumination.jpg)

在[遮挡示例](minecraft/shadow-demo.jpg)中先找直射边界，再到[洞穴间接光](minecraft/cave-lighting.jpg)和[天空光](minecraft/revamped-skylight.jpg)里找阴影内部的明暗变化。比较[彩色玻璃透光](minecraft/modern-room.jpg)和上图：前者是光穿过有色介质，后者由作者标为多次反弹。

图库另附[体积散射](minecraft/volumetric-lighting.jpg)、[实体投影](minecraft/entity-shadows.jpg)和[镜面高光](minecraft/specular-highlights.jpg)，可用于辨别暖雾、亮斑与墙面漫反射。

## 来源

- 望舒客栈：[HoYoLAB 图集 4562887](https://www.hoyolab.com/article/4562887)、[图集 13538600](https://www.hoyolab.com/article/13538600)。本地文件名保留帖子编号与原图顺序。
- 植被：[SIGGRAPH 海报原件](https://history.siggraph.org/wp-content/uploads/2022/12/2014-Poster-97-Murphy_Stylized-Trees-and-Landscapes.pdf)、[DreamWorks 论文](https://doi.org/10.1145/1179849.1179908)、[three.js 半球光说明](https://threejs.org/manual/pages/lights.html)。
- 体素光照：[Teardown 单帧拆解及图组](https://juandiegomontoya.github.io/teardown_breakdown.html)、[Rethinking Voxels 作者图库](https://modrinth.com/shader/rethinking-voxels/gallery)。
