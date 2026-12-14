# 无损性能优化（方案 A）设计

日期：2026-12-15
基准：`r5.10.1`（`81f5a90`）+ 已提交的 5 个无损优化提交（`2aa546c`–`03f249d`）

## 意图与现状

目标：继续在 Complementary Reimagined 上提高帧率，用户已选定
**仅无损优化**（不接受画面变化），且反馈是**所有场景都慢**。

「所有场景都慢」意味着瓶颈不在某个场景特效，而在每帧必跑的全屏
通用路径：地形光照（`gbuffers_terrain`/`mainLighting`）、`deferred1`
（SSAO+雾）、`composite`（反射时间累积）、`composite1`（反射合成+
体积光）、`composite4/5`（bloom+色调映射）、`composite6`（TAA）、
`final`。上一轮已处理其中几处，本轮换新热点，不重复。

没有基准脚本、没有本地可运行的 Minecraft 环境：帧率只能由用户在
游戏里同场景、同分辨率、同档位前后对比，本设计明确标注此限制。

## 目标与非目标

目标：

- 只删除可证明「结果不变」的重复/无效计算；
- 每处独立成一个提交，每处在提交说明中写明恒等理由（沿用上一轮风格）；
- 不改任何默认画质档位、define 默认值、质量参数。

非目标：

- 不做近似优化（`pow(x, 2.2)` 换近似、SSAO/shadow 偏移的 `cos/sin`
  查表等）——会改像素，与「仅无损」冲突；
- 不做方案 B（把仅依赖 uniform 的计算搬到顶点着色器 `flat` 传递）：
  改动面大，且多数驱动本就会提升 uniform 表达式，收益不确定；
- 不新增低配预设、不改 `shaders.properties` 的 profile；
- 不动上一轮 5 个提交，不启用未使用的 `composite2`。

## 约束

- 每个改动点必须能写出一行恒等论证，否则丢弃该点；
- 守卫条件必须用「已算出的因子恰为 0」这类与驱动无关的判据，
  不依赖 `smoothstep` 边序等实现定义行为；
- 所有 `#if` 组合必须能编译：新增守卫不得让变量在某配置下未定义。

## 方案与取舍

- **方案 A（选定）：定点无损删活。** 见下表。收益单项小、需攒几处
  才测得出，但零画面风险，可逐项回滚。
- **方案 B（否决）：顶点提升 uniform 计算。** 风险/收益不划算。
- **方案 C（延后）：先实机剖析再动手。** 需要 GPU 型号、分辨率、
  实际档位与 Iris 性能分析数据；方案 A 的点无需剖析即可证伪/证实，
  故先做 A；若之后仍不达标，再用 C 的数据决定下一步（例如分辨率
  墙不是无损优化能解决的）。

## 改动点（审计后成立的 6 处）

行号以 HEAD `03f249d` 为准。

1. **`shaders/program/composite1.glsl`（约 109–127、204–222）：
   `z0 == z1` 时复用 `viewPos`/`lViewPos`。**
   该文件对每像素用 `gbufferProjectionInverse` 分别从 `z0`、`z1`
   重建 viewPos 并求长度；不透明像素 `z0==z1` 时两次输入逐位相同、
   输出相同，第二次纯重复。改法：`z1 != z0` 时才重建，否则复用
   第一次的 viewPos（长度需在 LOD 的 `min()` 调整前保留原始值）。
   恒等理由：同输入同函数同结果。注意混合像素处可能有分支发散，
   这是已知风险，收益靠大面积不透明区。
2. **`shaders/lib/atmospherics/fog/mainFog.glsl`（74–78）：
   `DoCaveFog` 在 caveFactor 为 0 时跳过 `exp()`。**
   白天 `eyeBrightnessM≈1` 时 `GetCaveFactor()`（`caveFactor.glsl:5`）
   被 clamp 到 0，`fog` 恒 0、`mix` 无操作，但 `exp()` 每像素白算。
   恒等理由：0 × 任何有限值 = 0。
3. **`shaders/lib/atmospherics/fog/bloomFog.glsl`（16–45）：
   `GetBloomFog` 在 mult 为 0 时提前返回 1.0。**
   晴天白天（无雨、太阳近顶、非洞穴）时 mult≈0，`exp/pow2` 链
   （`bloomFog.glsl:18`）白算后又乘 0。该函数在 `composite1`
   （默认走 COMPOSITE1 路径）和 `composite5` 每像素调用。
   改法：先算 mult（含 `BLOOM_STRENGTH` 缩放），为 0 直接返回 1.0。
   恒等理由同第 2 点；`lViewPos` 由有限 viewPos 求长度，不为 NaN。
4. **`shaders/lib/lighting/mainLighting.glsl`（483）：
   `lxFactor == 0` 时跳过 `pow()`。**
   无天光（`lightmapY2==0`）且无自发光时指数为 0，`pow(正数, 0)`
   恒 1。守卫写成 `if (lxFactor > 0.0)`；基底
   `lightmapXM/60+0.001 ≥ 0.001 > 0`，`pow(x,0)=1` 成立。
5. **`shaders/program/composite5.glsl`：三处死计算。**
   - `dither` 纹理取样（192 行起）：实际只被 `DoBloom` 的未用参数
     和 `LENSFLARE_MODE > 0` 时的 `DoLensFlare` 使用；默认
     `LENSFLARE_MODE=0`（`common.glsl:159`）时纯浪费。守卫后须保证
     `DoBloom` 调用在所有配置下参数存在（不取样时传常量，`DoBloom`
     内部确实不用该参数，147 行已注释）。
   - `LinearToRGB`（31–34）：三通道全 ≥ `0.0031308` 时 `mix` 对
     每通道都选 pow 分支，线性分支结果不参与；全亮时只算 pow 分支
     与原结果逐通道相同。
   - `darkLift`（69–71）：先算 `darkLift`，为 0 时 `mix` 因子为 0，
     `pow(color, 1/2.2)` 可跳过。守卫用已算出的 `darkLift == 0`，
     不判断 luminance 本身，避开反序 `smoothstep` 的实现定义问题。
6. **`shaders/lib/antialiasing/taa.glsl`（106–132）：
   `NeighbourhoodClamping` 循环不变式外提。**
   `GetLinearDepth(z0)`、`GetLinearDepth(z1)`（116–117）在 8 次循环
   里每轮重算，入参与循环无关。外提一个纯函数调用，恒等。
   顺带 `composite.glsl`（149–156）的 `roughNoise` 三次取样在
   `noiseMult == 0`（`smoothnessD == 1`）时结果恒 0，可守卫跳过；
   此点收益窄（镜面像素才触发），审计时若实现中发现不成立即丢弃。

已审计并排除的点（勿再提出）：

- GGX 跳过（`smoothnessG==0` 时 specular 非零，跳过会改像素）；
- SSAO/shadow 的 `cos/sin` 偏移（换查表是近似）；
- `uniform` 提升到顶点（方案 B，已否决）；
- `pow(color, vec3(2.2))` 等幂函数换近似（改像素）。

## 验证

本地能做的：

- 逐点 diff 复核 + 提交说明含恒等理由；
- `#if` 组合检查：每个新守卫在所有相关 define 组合下变量有定义、
  路径可达（重点是 `composite5` 的 `dither`、`composite1` 的
  长度变量）；
- 仓库既有检查保持启用（本仓库无测试脚本；本地无法编译 Iris
  shader 包，独立 GLSL 编译也无法处理其 include/内建 uniform）。

必须由用户在游戏验证（本环境未验证）：

- 加载 shader 包无编译错误（看 Iris 日志）；
- 同一场景、视角、时间、天气、渲染距离、分辨率、档位下，
  前后各测约 30 秒平均帧率（F3 或 Iris 性能覆盖层），并记录
  GPU 型号/分辨率/档位——截图对比因水波、摆动与 TAA 时序噪声
  不可逐像素比对，故以目视无变化 + 帧率数据为准；
- 若某点帧率反而下降（分支发散），按单提交粒度回滚该点。

## 风险

- `composite1` 的 `z0==z1` 分支在混合 warp 内可能发散，抵消收益；
  以实测为准，不行则回滚该点；
- 守卫判据依赖「0 × 有限值 = 0」：所涉输入由有限矩阵/纹理值得出，
  不应出现 NaN/Inf；若评审发现某点输入可能非有限，丢弃该守卫。
