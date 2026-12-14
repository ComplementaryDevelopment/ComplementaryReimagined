# 无损性能优化（方案 A）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在不改变任何像素结果、不改任何默认画质设置的前提下，删除全屏通用路径中 6 处可证明的重复/无效计算，提高帧率。

**Architecture:** 沿用上一轮（`2aa546c`–`03f249d`）风格：每处一个独立提交、提交说明写明恒等理由、按点可回滚。改动只用两类手法：结果恒定（因子为 0/指数为 0）时跳过计算、同输入的重复计算复用或外提。

**Tech Stack:** GLSL（Iris/OptiFine shader pack，`shaders/program/*.glsl`、`shaders/lib/**/*.glsl`）；无构建系统、无测试脚本，靠 git diff 复核 + 用户实机验证。

**Spec:** `docs/superpowers/specs/2026-12-15-lossless-performance-design.md`

## Global Constraints

- 仅无损优化：每处改动必须能写出一行恒等论证，否则丢弃该处（spec「约束」节）。
- 不改任何默认画质档位与 define 默认值：禁止修改 `shaders/lib/common.glsl` 的 define 值与 `shaders/shaders.properties` 的 profile。
- 守卫条件只用「已计算因子恰为 0」类判据，不依赖反序 `smoothstep` 等实现定义行为。
- 每处一个提交，提交信息写明恒等理由；某处实测变慢则单独 `git revert`。
- 本地无法编译验证 Iris shader 包：每任务以「基线模式存在 → 改后模式消失 → diff 仅含目标行 → `#if` 组合变量检查」代替测试循环，实机编译与帧率由用户按 Task 8 协议验证。
- 不动上一轮 5 个提交；不做被排除的近似优化（GGX 跳过、SSAO/shadow 查表、`pow(x,2.2)` 近似、顶点提升 uniform 计算）。

## Review Focus

- `composite5` 的 `dither` 守卫：`BLOOM_ENABLED==1 && LENSFLARE_MODE==0`（默认）时 `dither` 必须仍有定义供 `DoBloom(color, texCoord, dither, lViewPos)` 传参，否则编译错误。
- `composite1` 的长度复用：LOD 区块会用 `min()` 改写 `lViewPos`，复用时必须用未被 LOD 改写的值（`length(viewPos.xyz)` 重算长度，不复用变量 `lViewPos`）。
- `bloomFog` 提前返回：仅当缩放后 mult 恰为 0 才返回；`lViewPos` 为有限值时 `1.0 + 有限*0 == 1.0`，若评审发现可能 NaN/Inf 输入则丢弃此点。
- `LinearToRGB`/`darkLift` 守卫：只能在「原结果在定义域内不变」时成立；`pow(负数, 分数指数)` 属未定义域，本守卫在该域不比原代码差。
- `mainLighting` 的 `pow` 守卫：`lxFactor` 极小但 >0 时必须照常计算，守卫用严格 `> 0.0`。
- `taa` 外提：`GetLinearDepth` 是纯函数且入参循环不变，外提后循环内不得残留重复调用。

---

### Task 1: bloomFog 倍率为 0 时提前返回

**Files:**
- Modify: `shaders/lib/atmospherics/fog/bloomFog.glsl:16-45`

**Interfaces:**
- Consumes: 无（独立改动）。
- Produces: `GetBloomFog(float lViewPos)` 签名与返回值不变；OVERWORLD 分支内提前返回，未达尾部缩放行。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "bloomFog = pow2" shaders/lib/atmospherics/fog/bloomFog.glsl`
Expected: 输出第 18 行（`#ifdef OVERWORLD` 分支最先算的 exp 链）。

- [ ] **Step 2: 改写 OVERWORLD 分支**

把分支开头的 bloomFog 计算行删除；mult if/else 之后插入缩放、判零返回与 bloomFog 计算，使 OVERWORLD 分支以提前返回结尾。改后关键片段如下（NETHER/END 分支与尾部缩放/返回行不动，OVERWORLD 不再到达尾行）：

```glsl
        float bloomFogMult;
        if (isEyeInWater != 1) {
            bloomFogMult = (rainFactor2 * rainBloomAdd + nightBloomAdd * (1.0 - sunFactor)) * eyeBrightnessM;
            #ifdef CAVE_FOG
                bloomFogMult += GetCaveFactor() * caveBloomAdd;
            #endif
        } else {
            bloomFogMult = waterBloomAdd;
        }

        bloomFogMult *= BLOOM_STRENGTH * 8.33333;
        if (bloomFogMult == 0.0) return 1.0;

        float bloomFog = pow2(pow2(1.0 - exp(-lViewPos * (0.02 + 0.04 * float(isEyeInWater == 1)))));
        return 1.0 + bloomFog * bloomFogMult;
```

恒等理由：mult 与 bloomFog 互不依赖（纯 uniform 表达式，先后交换不改变结果）；mult 为 0 时原式 `1.0 + 有限*0 == 1.0`。

- [ ] **Step 3: 验证 diff 仅含 OVERWORLD 分支**

Run: `git diff -- shaders/lib/atmospherics/fog/bloomFog.glsl`
Expected: 删除 1 行、新增 6 行左右；NETHER/END 分支、尾部 `bloomFogMult *= BLOOM_STRENGTH * 8.33333;` 与返回行不变。

- [ ] **Step 4: Commit**

```bash
git add shaders/lib/atmospherics/fog/bloomFog.glsl
git commit -m "Return 1.0 from bloom fog when its multiplier is zero"
```

### Task 2: DoCaveFog 在系数为 0 时跳过 exp

**Files:**
- Modify: `shaders/lib/atmospherics/fog/mainFog.glsl:74-78`

**Interfaces:**
- Consumes: `GetCaveFactor()`（`caveFactor.glsl`，已包含）；`caveFogColor` uniform 全局变量（调用方已有）。
- Produces: `DoCaveFog(inout vec4 color, float lViewPos)` 签名不变。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "GetCaveFactor" shaders/lib/atmospherics/fog/mainFog.glsl`
Expected: 第 75 行 `DoCaveFog` 内一处（另有 171 行 atmospheric fog 内一处，本任务不改）。

- [ ] **Step 2: 守卫改写**

```glsl
    void DoCaveFog(inout vec4 color, float lViewPos) {
        float caveFactor = GetCaveFactor();
        if (caveFactor > 0.0) {
            float fog = caveFactor * (0.9 - 0.9 * exp(- lViewPos * 0.015));
            color = mix(color, vec4(caveFogColor, 0.0), fog);
        }
    }
```

恒等理由：`caveFactor == 0` 时原 `fog == 0`、`mix(color, _, 0)` 不改变 color；`GetCaveFactor()` 被 clamp 到 ≥0，不存在负值分支。

- [ ] **Step 3: 验证 diff 仅含 DoCaveFog**

Run: `git diff -- shaders/lib/atmospherics/fog/mainFog.glsl`
Expected: 仅 `DoCaveFog` 函数体 5 行区域变化；`#ifdef CAVE_FOG` 包裹与 `SULFUR_CAVE_FOG`/`ICE_CAVE_FOG` 相关调用不变。

- [ ] **Step 4: Commit**

```bash
git add shaders/lib/atmospherics/fog/mainFog.glsl
git commit -m "Skip cave fog exp when cave factor is zero"
```

### Task 3: TAA 邻域夹紧的循环不变式外提

**Files:**
- Modify: `shaders/lib/antialiasing/taa.glsl:106-132`（`NeighbourhoodClamping`）

**Interfaces:**
- Consumes: `GetLinearDepth(float)`（本文件已使用）；`z0`、`z1` 为函数参数。
- Produces: 函数签名与行为不变。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "GetLinearDepth(z0)\|GetLinearDepth(z1)" shaders/lib/antialiasing/taa.glsl`
Expected: 第 116–117 行，位于 8 次邻域循环内。

- [ ] **Step 2: 外提至循环前**

```glsl
    float z0Linear = GetLinearDepth(z0);
    float z1Linear = GetLinearDepth(z1);
    for (int i = 0; i < 8; i++) {
        ivec2 texelCoordM2 = texelCoordM1 + neighbourhoodOffsets[i];

        float z0CheckLinear = GetLinearDepth(texelFetch(depthtex0, texelCoordM2, 0).r);
        float z1CheckLinear = GetLinearDepth(texelFetch(depthtex1, texelCoordM2, 0).r);
        if (max(abs(z0CheckLinear - z0Linear), abs(z1CheckLinear - z1Linear)) > 0.09) {
```

删除原循环内 `float z0Linear = ...`、`float z1Linear = ...` 两行。恒等理由：纯函数、入参只来自函数参数，8 轮取值相同。

- [ ] **Step 3: 验证 diff 仅移动两行**

Run: `git diff -- shaders/lib/antialiasing/taa.glsl`
Expected: 两行从循环内移到循环前，循环体其余内容（含 `colortex6` 叶子判定）不变。

- [ ] **Step 4: Commit**

```bash
git add shaders/lib/antialiasing/taa.glsl
git commit -m "Hoist loop-invariant linear depths out of TAA neighbourhood clamp"
```

### Task 4: mainLighting 在 lxFactor 为 0 时跳过 pow

**Files:**
- Modify: `shaders/lib/lighting/mainLighting.glsl:479-484`

**Interfaces:**
- Consumes: 上文已算出的 `lxFactor`（`float`，经 `max0` 后）、`lightmapXM`。
- Produces: `DoLighting` 行为不变；`blockLighting` 不变。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "0.09 \* lxFactor" shaders/lib/lighting/mainLighting.glsl`
Expected: 第 483 行。

- [ ] **Step 2: 守卫改写**

```glsl
            lxFactor = max0(lxFactor - emission * 1000000.0);
            if (lxFactor > 0.0) blockLighting *= pow(lightmapXM / 60.0 + 0.001, 0.09 * lxFactor);
```

恒等理由：基底 `≥ 0.001 > 0`，`pow(正数, 0) == 1`，跳过乘 1 不改变 `blockLighting`；`lxFactor > 0` 时用原表达式逐位计算。

- [ ] **Step 3: 验证 diff 仅含一行**

Run: `git diff -- shaders/lib/lighting/mainLighting.glsl`
Expected: 仅第 483 行加守卫；周围 `isEyeInWater`、`lightFogTweaks` 行不变。

- [ ] **Step 4: Commit**

```bash
git add shaders/lib/lighting/mainLighting.glsl
git commit -m "Skip lighting pow when its exponent factor is zero (pow(x,0)=1)"
```

### Task 5: composite5 删除三处死计算

**Files:**
- Modify: `shaders/program/composite5.glsl`（`LinearToRGB` 31–34、`DoCompTonemap` 内 69–71、`main` 内 192–195 与 201–203）

**Interfaces:**
- Consumes: `DoBloom(color, texCoord, dither, lViewPos)` —— 其内部（123–148）不使用 `dither`（147 行已注释）；`DoLensFlare` 仅在 `LENSFLARE_MODE > 0 && defined OVERWORLD` 下调用。
- Produces: `main` 中 `dither` 变量在全部配置下有定义；`LinearToRGB`/`DoCompTonemap` 对外签名不变。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "dither" shaders/program/composite5.glsl`
Expected: 取样在 192 行、TAA 变换 193–195、传参 202、lensflare 使用 234。

- [ ] **Step 2a: dither 取样守卫**

```glsl
    #if LENSFLARE_MODE > 0 && defined OVERWORLD
        float dither = texture2DLod(noisetex, texCoord * view / 128.0, 0.0).b;
        #ifdef TAA
            dither = fract(dither + goldenRatio * mod(float(frameCounter), 3600.0));
        #endif
    #else
        float dither = 0.0;
    #endif
```

恒等理由：不取样分支中 `dither` 的唯一可达使用者是参数被忽略的 `DoBloom`，传 0.0 与传真值对输出无影响；lensflare 开启时走原取样路径。注意第 202 行 `DoBloom(color, texCoord, dither, lViewPos)` 不改。

- [ ] **Step 2b: LinearToRGB 全亮短路**

```glsl
void LinearToRGB(inout vec3 color) {
    const vec3 k = vec3(0.055);
    if (min(min(color.r, color.g), color.b) >= 0.0031308)
        color = (vec3(1.0) + k) * pow(color, vec3(1.0 / 2.4)) - k;
    else
        color = mix((vec3(1.0) + k) * pow(color, vec3(1.0 / 2.4)) - k, 12.92 * color, lessThan(color, vec3(0.0031308)));
}
```

恒等理由：原 `mix(a, b, lessThan(color, vec3(0.0031308)))` 逐通道选择；三通道全 ≥ 阈值时选择掩码全假，结果恒为 a 分支（边界 `>=` 与 `lessThan` 的严格 `<` 互补，含等号归 a 分支一致）。`pow(负数,1/2.4)` 本属未定义域，短路不扩大该域。

- [ ] **Step 2c: darkLift 为 0 时跳过 smoothColor**

```glsl
    float darkLift = smoothstep(darkLiftStart, 0.0, initialLuminance);
    if (darkLift > 0.0) {
        vec3 smoothColor = pow(color, vec3(1.0 / 2.2));
        colorOut = mix(colorOut, smoothColor, darkLift * darkLiftMix * max0(0.55 - abs(1.05 - TM_CONTRAST)) / 0.55);
    }
```

恒等理由：`darkLift == 0` 时 mix 因子为 0、原结果为 colorOut 本身；守卫用已算出的 `darkLift` 而非 luminance 阈值，不依赖反序 smoothstep 的实现定义。`darkLift > 0` 时用原表达式逐位计算。

- [ ] **Step 3: 验证 diff 与 dither 全配置有定义**

Run: `git diff -- shaders/program/composite5.glsl`，人工核对三处 hunk 分别对应 2a/2b/2c。
Run: `grep -n "dither" shaders/program/composite5.glsl`
Expected: `dither` 的定义取样与 `float dither = 0.0;` 两分支齐全；202、234 行引用点不变；`#if LENSFLARE_MODE > 0 && defined OVERWORLD` 与 233 行 lensflare 调用条件相同。

- [ ] **Step 4: Commit**

```bash
git add shaders/program/composite5.glsl
git commit -m "Drop dead dither fetch and guarded pow branches in tonemap composite"
```

### Task 6: composite1 在 z0==z1 时复用 viewPos

**Files:**
- Modify: `shaders/program/composite1.glsl`（204–222 的 viewPos1 重建段；109–127 的 z0 段不动）

**Interfaces:**
- Consumes: `viewPos`(vec4，z0 重建结果)、`z0`、`z1`（`float`，depth texel 原值）。
- Produces: `viewPos1`(vec4)、`lViewPos1`(float)，供反射后区块（204 行起）与 LOD `min()` 区块使用，与原值逐位相同。

- [ ] **Step 1: 确认基线模式存在**

Run: `grep -n "screenPos1\|lViewPos1" shaders/program/composite1.glsl`
Expected: 204–207 重建段，220–221 LOD `min()` 段。

- [ ] **Step 2: 等值复用改写**

```glsl
    vec4 viewPos1;
    float lViewPos1;
    if (z1 == z0) {
        viewPos1 = viewPos;
        lViewPos1 = length(viewPos.xyz);
    } else {
        vec4 screenPos1 = vec4(texCoord, z1, 1.0);
        viewPos1 = gbufferProjectionInverse * (screenPos1 * 2.0 - 1.0);
        viewPos1 /= viewPos1.w;
        lViewPos1 = length(viewPos1.xyz);
    }
```

220 行起的 LOD 区块（`z1lod`/`viewPos1Lod`/`lViewPos1 = min(...)`）原样保留在改写段之后。恒等理由：`z1 == z0` 时两次矩阵变换输入逐位相同、输出相同；`lViewPos1` 用 `length(viewPos.xyz)` 现算，不复用可能已被 LOD `min()` 改写的 `lViewPos` 变量（见 Review Focus）。

- [ ] **Step 3: 验证 diff 仅含 viewPos1 段**

Run: `git diff -- shaders/program/composite1.glsl`
Expected: 仅 204–207 换成上片段；209–222 的 `z1lod` 声明与 LOD min 行为不变；`viewPos1` 后续使用者（239–240 `playerPos`、250–251 体积光参数）引用名不变。

- [ ] **Step 4: Commit**

```bash
git add shaders/program/composite1.glsl
git commit -m "Reuse view position for opaque pixels in composite1"
```

### Task 7: composite 在 noiseMult 为 0 时跳过 roughNoise 取样（带否决门）

**Files:**
- Modify: `shaders/program/composite.glsl`（149–158）

**Interfaces:**
- Consumes: `noiseMult`（131–147 已算出，`noiseMult *= pow2(1.0 - smoothnessD)` 后）。
- Produces: `roughNoise` 三分量在 `noiseMult == 0` 时为 `vec3(0.0)`，与原表达式结果相同（纹理值有限）。

- [ ] **Gate: 先证明可跳过，否则丢弃本任务**

Run: `grep -n "noiseMult" shaders/program/composite.glsl`
Expected: 133/135 行同为 0.3（两 TAA 分支一致）、141–145 部分乘子、147 行 `noiseMult *= pow2(1.0 - smoothnessD)`。
判定标准：`noiseMult == 0` ⟺ 147 行后乘子链结果为 0，此时原 `roughNoise = 0 * (fract(...) - 0.5) == 0`。若评审发现 `noiseMult` 还可被 0 以外来源归零并影响下文，丢弃本任务并在汇报中说明，不强行提交。

- [ ] **Step 1: 改写三取样段**

```glsl
            vec3 roughNoise = vec3(0.0);
            if (noiseMult > 0.0) {
                vec3 roughNoiseSample = vec3(
                    texture2DLod(noisetex, roughCoord, 0.0).r,
                    texture2DLod(noisetex, roughCoord + 0.09375, 0.0).r,
                    texture2DLod(noisetex, roughCoord + 0.1875, 0.0).r
                );
                roughNoiseSample = fract(roughNoiseSample + vec3(dither, dither * goldenRatio, dither * pow2(goldenRatio)));
                roughNoise = noiseMult * (roughNoiseSample - vec3(0.5));
            }
```

（`roughCoord` 声明行保留；恒等理由：`noiseMult > 0` 时与原表达式逐位相同；`== 0` 时原结果为零向量。）

- [ ] **Step 2: 验证 diff 仅含 roughNoise 区域**

Run: `git diff -- shaders/program/composite.glsl`
Expected: 仅 149–156 区域变化；`refNormal = normalM + roughNoise`（158 行）不变。

- [ ] **Step 3: Commit**

```bash
git add shaders/program/composite.glsl
git commit -m "Skip reflection rough-noise fetches when noise multiplier is zero"
```

### Task 8: 全分支复核与实机验证交接

**Files:**
- 无文件改动（除非复核发现问题，按单点粒度 `git revert` 对应提交）。

**Interfaces:**
- Consumes: Task 1–7 的提交（以计划文档提交之后、Task 1 之前的 HEAD 为基线）。
- Produces: 复核结论 + 交给用户的实机测试协议与待回收数据（GPU/分辨率/档位/前后平均帧率）。

- [ ] **Step 1: 逐提交复核恒等理由与 diff 边界**

Run: `git diff <Task 1 前的 HEAD 短哈希>..HEAD --stat`（执行 Task 1 前先用 `git rev-parse --short HEAD` 记录基线）
Expected: 只出现 `bloomFog.glsl`、`mainFog.glsl`、`taa.glsl`、`mainLighting.glsl`、`composite5.glsl`、`composite1.glsl`、`composite.glsl`（Task 7 被否决时缺席）。再逐个 `git show <任务提交>`，核对与 spec 改动表一致，且 `common.glsl`、`shaders.properties` 未出现在 diff 中。

- [ ] **Step 2: `#if` 组合静态检查**

按各任务 Step 3 的核对点重新 `grep`：`composite5` 的 `dither` 两分支定义齐全；`composite1` 的 `viewPos1`/`lViewPos1` 在 DH/VOXY 与非 DH/VOXY 两种编译路径下都有赋值；`bloomFog` 的 OVERWORLD 提前返回不影响 NETHER/END 分支编译结构。

- [ ] **Step 3: 向用户交付实机协议（不在本环境执行）**

把以下内容发给用户并回收结果：加载新包确认 Iris 日志无 shader 错误；同一存档/视角/时间/天气/渲染距离/分辨率/档位，前后各开着 F3 帧率显示静止 30 秒记录平均 FPS，并告知 GPU 型号、分辨率、所用 profile。目视检查画面无变化。某点若实测变慢，按提交粒度回滚并重新汇报，不在本环境虚报帧率收益。

- [ ] **Step 4: 汇总汇报**

向用户报告：实际提交列表（哈希+标题）、每处一句话恒等理由、本地已验证项（diff 复核、grep 检查、git log --stat 输出）、未验证项（实机编译、帧率变化），及 Task 7 是否被否决与原因。
