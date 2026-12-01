# 黑市

地球段的地下货场。18 个运输箱分四条航线运行。中厅两条航线各有 3 个，靠墙的两条航线各有 6 个，各条线路的发车间隔和增减速不同，每个运输箱都有减速下降的接驳段。飞行箱的碰撞随箱体转向。角色跳到箱顶后随箱体一起平移和升降，迈出箱顶或再次跳跃就会离开。浅灰绿的复合材料箱带有橡胶包角和模压筋条，可用刀破坏，掉出电芯、线圈、电路板和箱板，留下露出导轨的浅内胆。冷色钢箱有外露螺栓和护角，能挡住刀刃。每条航线都有一只复合材料飞行箱，劈开后零件和失去动力的底盘会沿原来的飞行方向散落。站在复合材料箱顶时，低头对准箱盖按左键可向下劈。

墙面交互的默认键位是 F。两侧可打开电源柜与冷却柜看内部。西墙的验货台扫过三个零件，分别显示通过或异常。东墙排风启动后百叶开启，风扇拉动示风条。后墙的开关会点亮检修区。靠近操作件时显示交互键和简短操作名。

开场承接回廊实验舱的黑场，从面部特写绕到背后，随主角走近、开箱和取剑，再切第一人称点亮光刃。阵亡重试或关内重开直接回到战斗起点，同时复位货箱和墙柜。黑市中按 F8 切换调试无敌，当前关内重试保留状态。

[warehouse_arena.gd](src/arena/warehouse_arena.gd) 维护建筑和坡道，[warehouse_freight.gd](src/arena/warehouse_freight.gd) 维护货箱、泊位和航线，[warehouse_components.gd](src/arena/warehouse_components.gd) 维护内胆与零件模型，[warehouse_fixtures.gd](src/arena/warehouse_fixtures.gd) 维护墙柜和掉落，[warehouse_wall.gd](src/arena/warehouse_wall.gd) 维护墙面的设备与管线，[warehouse_intro.gd](src/arena/warehouse_intro.gd) 维护开场，[warehouse_level.gd](src/arena/warehouse_level.gd) 维护战斗与交互。
