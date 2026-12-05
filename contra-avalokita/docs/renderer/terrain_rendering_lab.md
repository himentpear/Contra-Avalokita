# Contra-Avalokita · 地形渲染实验场

本原型只接入独立场景，不改变正式启动入口、原测试场、窗口伸缩策略或 Compatibility 渲染后端。现有玩家、训练 AI、角色 SDF、IK/FK、武器和战斗代码仍由原模块处理。使用 Godot 4.7.1 打开 `scenes/levels/terrain_rendering_lab.tscn`，按 F6 运行当前场景。

## 操作

- A/D 或方向键移动，Shift 冲刺，空格跳跃，J 攻击，L 格挡，E 装备，U/I 装剑或收剑（以已有绑定为先）。
- Shift+左键挖；Shift+右键放。1–6 切换材质；只能将瓦片接到已有固体上，不能放进角色，承重与保护格不可挖。
- Shift+1–6 跳到车站、仪式区、洞穴、金属平台、冷暖灯交界和高处结构区。上方的独立开关可切换网格、分块、碰撞、遮光、材质、AO、光照采样和各视觉效果，其中 vertical_shaft 显式覆盖 Y 视差。
- F5 固定种子 38105；F6 随机种子；F8 保存、F9 读取实验专用增量；F10 隐藏界面；F11 测量 8 秒帧时间。实验存档不接管正式 SaveManager，也不会改写正式存档。

## 结构

- `terrain_world.gd` 管理按全局坐标生成的 32×32 分块、六种材质、耐久、占据、透光、结构标记和增量存档；固定模板连接站台、仪式区、竖井与洞穴，盐值隔离结构变化和地层随机流。
- 角色碰撞高 74px；8、16、32px 分别约为 9.25、4.63、2.31 格。原型选 16px，不动人物比例。主甲板按 105px/s、起跳 245px/s、重力 650px/s² 核验净空和缺口；它只验证保守几何，不等于洞穴、爬墙和所有随机种子的实机通关。
- `terrain_chunk_view.gd` 以 4 位占据掩码生成 16 类 Dual-Grid 图形；对角状态不强行连为一体，内部分材质、边缘按优先级着色。编辑只刷新受影响分块及接缝邻居。碰撞沿逻辑格合并，灯光遮挡使用合并后的实体边缘；视觉倒角不会挪动碰撞面。
- `terrain_lab_visuals.gd` 和视觉 Profile 由 Antigravity 实现。四层背景、两层前景、冷暖色调、独立光束/自发光、空气透视、前景淡出、暗角与竖井配置挂在独立场景里。场景中的冷暖灯共享给地形与角色；装饰背景灯仅照背景。角色使用原控制器的材质、描边与接触影能力，实验子类增加了地形遮挡、实际光半径和等强反向光处理。
- 左右视差与 Z 顺序由 Profile 控制。玩家所在平面不做视差，固定后墙与逻辑格共用世界坐标。

## 验证方法

```text
godot --headless --path . --script res://tests/terrain_rendering_lab_test.gd
godot --path . --resolution 1280x720 --scene res://scenes/levels/terrain_rendering_lab.tscn -- --terrain-evidence
godot --path . --resolution 1280x720 --scene res://scenes/levels/terrain_rendering_lab.tscn -- --terrain-evidence --without-lab-visuals
```

详见 [视觉与性能记录](../../artifacts/terrain_lab/REPORT.md)。原型暂不含正式法线贴图、分层景深模糊、粒子体系、湿润材质高光、完整多材质过渡图集、全局流式分块、随机关卡全路线认证或刚体坍塌。当前六种材质都为不透明固体，配置字段允许后续扩展。本轮没有推送、发布或合并。
