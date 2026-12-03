#ifndef INCLUDE_VOXELIZATION
    #define INCLUDE_VOXELIZATION

    #extension GL_ARB_shader_bit_encoding : enable

    #if COLORED_LIGHTING_INTERNAL <= 512
        const ivec3 voxelVolumeSize = ivec3(COLORED_LIGHTING_INTERNAL, COLORED_LIGHTING_INTERNAL * 0.5, COLORED_LIGHTING_INTERNAL);
    #else
        const ivec3 voxelVolumeSize = ivec3(COLORED_LIGHTING_INTERNAL, 512 * 0.5, COLORED_LIGHTING_INTERNAL);
    #endif

    const ivec3 brickGrid = voxelVolumeSize >> 3;
    const uint volumeBrickCount = uint(brickGrid.x * brickGrid.y * brickGrid.z);
    const int actLayerLightSource = 2;
    const int actLayerState = 3;
    const uint actFlagAnyLight = 1u;
    const uint actFlagAnyChange = 2u;
    const uint actFlagFaceShift = 2u;

    ivec3 GetBrickFlagTexel(ivec3 storageBrick, int layer) {
        return storageBrick + ivec3(0, 0, layer * brickGrid.z);
    }

    ivec3 PickBoxCorner(ivec3 lo, ivec3 hi, int i) {
        return ivec3((i & 1) != 0 ? hi.x : lo.x, (i & 2) != 0 ? hi.y : lo.y, (i & 4) != 0 ? hi.z : lo.z);
    }

    #ifdef SHADOWCOMP
        #define OPTIMIZATION_ACT_BEHIND_PLAYER
        #define OPTIMIZATION_ACT_HALF_RATE_SPREADING
        #if defined OPTIMIZATION_ACT_BEHIND_PLAYER && !defined COLORED_LIGHT_FOG
            #define ACT_RETAIN_BEHIND_PLAYER
        #endif
    #endif

    #ifdef COLORED_DYNAMIC_LIGHTING
        // Dropped item lights are stored in the voxel as lightId + ITEM_LIGHT_VOXEL_OFFSET (item id 2 -> 4098)
        // Real IDs never reach 4096, so shadowcomp can tell "came from an item" by the value alone
        #define ITEM_LIGHT_VOXEL_OFFSET 4096u

        // Light emitting entities are stored in the voxel as lightId + ENTITY_LIGHT_VOXEL_OFFSET (entity id 2 -> 8194)
        #define ENTITY_LIGHT_VOXEL_OFFSET 8192u
    #endif

    float effectiveACTdistance = min(float(COLORED_LIGHTING_INTERNAL), shadowDistance * 2.0);

    // Must match voxelDistance in gbuffers_terrain.glsl!
    #if WORLD_SPACE_REFLECTIONS_INTERNAL == -1
        const float safeZoneDistance = 32.0;
    #else
        const float safeZoneDistance = 64.0;
    #endif

    vec3 transform(mat4 m, vec3 pos) {
        return mat3(m) * pos + m[3].xyz;
    }

    vec3 SceneToVoxel(vec3 scenePos) {
        return scenePos + cameraPositionBestFract + (0.5 * vec3(voxelVolumeSize));
    }

    bool CheckInsideVoxelVolume(vec3 voxelPos) {
        #ifdef SHADOW
            return all(greaterThanEqual(voxelPos, vec3(0.0))) && all(lessThan(voxelPos, vec3(voxelVolumeSize)));
        #else
            voxelPos -= voxelVolumeSize / 2;
            voxelPos += sign(voxelPos) * 0.95;
            voxelPos += voxelVolumeSize / 2;
            voxelPos /= vec3(voxelVolumeSize);
            return clamp01(voxelPos) == voxelPos;
        #endif
    }

    const uint voxelMapLaneMask = 65535u;

    ivec3 GetVoxelMapTexel(ivec3 pos) {
        return ivec3(pos.x >> 1, pos.yz);
    }

    uint GetVoxelMapShift(ivec3 pos) {
        return uint(pos.x & 1) << 4u;
    }

    // begin must clear a brick's voxels that changed before its parity comes back
    const uint voxelStampBit = 16384u;

    uint GetVoxelStamp() {
        return int(framemod2) != 0 ? voxelStampBit : 0u;
    }

    uint GetVoxelVolumeRaw(ivec3 pos) {
        uint lane = (texelFetch(voxel_sampler, GetVoxelMapTexel(pos), 0).x >> GetVoxelMapShift(pos)) & voxelMapLaneMask;
        return (lane & voxelStampBit) == GetVoxelStamp() ? lane & ~voxelStampBit : 0u;
    }

    uint GetVoxelVolume(ivec3 pos) {
        return GetVoxelVolumeRaw(pos) & 32767u;
    }

    #if defined SHADOW && defined VERTEX_SHADER
        uint VoxelMapAtomicUpdate(ivec3 pos, uint value, bool keepMax) {
            ivec3 texel = GetVoxelMapTexel(pos);
            uint shift = GetVoxelMapShift(pos);
            uint mask = voxelMapLaneMask << shift;
            uint stamp = GetVoxelStamp();
            uint old = imageLoad(voxel_img, texel).x;
            while (true) {
                uint lane = (old & mask) >> shift;
                uint previous = (lane & voxelStampBit) == stamp ? lane & ~voxelStampBit : 0u;
                uint updated = (keepMax ? max(previous, value) : value) | stamp;
                if (updated == lane) return previous;
                uint seen = imageAtomicCompSwap(voxel_img, texel, old, (old & ~mask) | (updated << shift));
                if (seen == old) return previous;
                old = seen;
            }
            return 0u;
        }

        uint VoxelMapAtomicExchange(ivec3 pos, uint value) {
            return VoxelMapAtomicUpdate(pos, value, false);
        }

        uint VoxelMapAtomicMax(ivec3 pos, uint value) {
            return VoxelMapAtomicUpdate(pos, value, true);
        }
    #endif

    #if defined ACT_TRACK_CAMERA_DELTA || (defined SHADOW && defined VERTEX_SHADER) || defined SHADOWCOMP || defined ACT_VOXEL_CLEAR
        #include "/lib/voxelization/actState.glsl"
    #endif

    ivec3 GetFloodfillCameraBlock() {
        #ifdef ACT_TRACK_CAMERA_DELTA
            return GetHistoryCameraBlock(0);
        #else
            return cameraPositionBestInt;
        #endif
    }

    ivec3 GetLightStorageOffset(ivec3 cameraBlock) {
        #if COLORED_LIGHTING_INTERNAL == 128 || COLORED_LIGHTING_INTERNAL == 256 || COLORED_LIGHTING_INTERNAL == 512 || COLORED_LIGHTING_INTERNAL == 1024
            return (cameraBlock - voxelVolumeSize / 2) & (voxelVolumeSize - 1);
        #else
            return (cameraBlock - voxelVolumeSize / 2 + voxelVolumeSize * 1048576) % voxelVolumeSize;
        #endif
    }

    ivec3 GetCurrentLightStorageOffset() {
        return GetLightStorageOffset(GetFloodfillCameraBlock());
    }

    ivec3 VoxelToLightStorage(ivec3 voxelPos, ivec3 storageOffset) {
        ivec3 storagePos = voxelPos + storageOffset;
        return storagePos - voxelVolumeSize * ivec3(greaterThanEqual(storagePos, voxelVolumeSize));
    }

    ivec3 LightStorageToVoxel(ivec3 storagePos, ivec3 storageOffset) {
        ivec3 voxelPos = storagePos - storageOffset;
        return voxelPos + voxelVolumeSize * ivec3(lessThan(voxelPos, ivec3(0)));
    }

    vec4 GetComplexLightVolume(vec3 pos, sampler3D ff_sampler) {
        vec4 lightVolume = vec4(0.0);

        #ifndef ACT_CORNER_LEAK_FIX_FOR_WSR
            #if defined COMPOSITE || defined COMPOSITE1 || defined DEFERRED1
                #undef ACT_CORNER_LEAK_FIX
            #endif
        #endif

        ivec3 storageOffset = GetCurrentLightStorageOffset();

        #ifndef ACT_CORNER_LEAK_FIX
            // Clamping here so the edge of the volume still acts like clamp to edge
            const vec3 halfTexel = 0.5 / vec3(voxelVolumeSize);
            vec3 uvw = fract(clamp(pos, halfTexel, 1.0 - halfTexel) + vec3(storageOffset) / vec3(voxelVolumeSize));
            if (all(lessThanEqual(abs(uvw - 0.5), 0.5 - halfTexel))) {
                lightVolume = texture(ff_sampler, uvw);
            } else {
                // The filter would blend across the wrap here, so we take two taps per seam axis instead
                vec3 seam = vec3(greaterThan(abs(uvw - 0.5), 0.5 - halfTexel));
                vec3 frac = fract(uvw * vec3(voxelVolumeSize) - 0.5);
                vec3 lastTexel = mix(uvw, 1.0 - halfTexel, seam);
                vec3 firstTexel = mix(uvw, halfTexel, seam);
                for (int i = 0; i < 8; i++) {
                    vec3 side = vec3(i & 1, (i >> 1) & 1, (i >> 2) & 1);
                    if (any(greaterThan(side, seam))) continue;
                    vec3 w = mix(vec3(1.0), mix(1.0 - frac, frac, side), seam);
                    lightVolume += w.x * w.y * w.z * textureLod(ff_sampler, mix(lastTexel, firstTexel, side), 0.0);
                }
            }
        #else
            // Manual light filtering - Optimized by Gemini - I don't like AI either but my version was so much slower :(
            ivec3 posTX = ivec3(pos * voxelVolumeSize);
            vec3 texPos = pos * vec3(voxelVolumeSize) - 0.5;
            ivec3 base  = ivec3(floor(texPos));
            vec3 frac   = fract(texPos);

            // If one filtered tap is zero then all 8 texels are zero, so we can leave early.
            // Can't do this near the wrap since the tap would blend the wrong texels there
            const vec3 halfTexel = 0.5 / vec3(voxelVolumeSize);
            vec3 uvw = fract(clamp(pos, halfTexel, 1.0 - halfTexel) + vec3(storageOffset) / vec3(voxelVolumeSize));
            if (all(lessThanEqual(abs(uvw - 0.5), 0.5 - halfTexel)) && textureLod(ff_sampler, uvw, 0.0) == vec4(0.0)) return vec4(0.0);

            vec3 w[2] = vec3[2](1.0 - frac, frac);
            float lightDivide = 0.0;

            // Cache the three axial neighbors relative to posTX that lead toward the 'base+1' side
            bool airX = int(GetVoxelVolume(posTX + ivec3(base.x + 1 == posTX.x ? -1 : 1, 0, 0))) == 0;
            bool airY = int(GetVoxelVolume(posTX + ivec3(0, base.y + 1 == posTX.y ? -1 : 1, 0))) == 0;
            bool airZ = int(GetVoxelVolume(posTX + ivec3(0, 0, base.z + 1 == posTX.z ? -1 : 1))) == 0;

            // Converting this here because the mesa compiler cannot share this across the loop's branches
            ivec3 voxelLo = clamp(base, ivec3(0), voxelVolumeSize - 1);
            ivec3 voxelHi = clamp(base + 1, ivec3(0), voxelVolumeSize - 1);
            ivec3 storageLo = VoxelToLightStorage(voxelLo, storageOffset);
            ivec3 storageHi = VoxelToLightStorage(voxelHi, storageOffset);

            bvec3 besideLo = notEqual(voxelLo, posTX);
            bvec3 besideHi = notEqual(voxelHi, posTX);
            bool reachXY = airX || airY;
            bool reachYZ = airY || airZ;
            bool reachXZ = airX || airZ;

            for (int z = 0; z <= 1; z++) {
                for (int y = 0; y <= 1; y++) {
                    for (int x = 0; x <= 1; x++) {
                        bool besideX = x == 0 ? besideLo.x : besideHi.x;
                        bool besideY = y == 0 ? besideLo.y : besideHi.y;
                        bool besideZ = z == 0 ? besideLo.z : besideHi.z;

                        // Light Leak Logic
                        if (besideX && besideY && besideZ) continue;
                        if (besideX && besideY && !besideZ && !reachXY) continue;
                        if (besideY && besideZ && !besideX && !reachYZ) continue;
                        if (besideX && besideZ && !besideY && !reachXZ) continue;

                        ivec3 storagePos = ivec3(x == 0 ? storageLo.x : storageHi.x, y == 0 ? storageLo.y : storageHi.y, z == 0 ? storageLo.z : storageHi.z);
                        vec4 cornerLight = texelFetch(ff_sampler, storagePos, 0);
                        float weight = w[x].x * w[y].y * w[z].z;

                        // The floodfill marks solid blocks with -0.0 in red.
                        // With the fog off it doesn't write behind the player, so we read the voxel map instead
                        #ifdef COLORED_LIGHT_FOG
                            if (floatBitsToUint(cornerLight.r) == 0x80000000u) weight = 0.0;
                        #else
                            ivec3 p = ivec3(x == 0 ? voxelLo.x : voxelHi.x, y == 0 ? voxelLo.y : voxelHi.y, z == 0 ? voxelLo.z : voxelHi.z);
                            if (GetVoxelVolume(p) == 1u) continue;
                        #endif

                        lightVolume += weight * cornerLight;
                        lightDivide += weight;
                    }
                }
            }

            if (lightDivide > 0.0) lightVolume /= lightDivide;
        #endif

        return lightVolume;
    }

    vec4 GetLightVolume(vec3 pos) {
        vec4 lightVolume = vec4(0.0);

        if (int(framemod2) == 0) {
            lightVolume = GetComplexLightVolume(pos, floodfill_sampler_copy);
        } else {
            lightVolume = GetComplexLightVolume(pos, floodfill_sampler);
        }

        return lightVolume;
    }

    /* Value ranges of the voxel (16 bits). Keep them apart, shadowcomp.glsl and heldLighting.glsl rely on it:
    0                                                 Air
    1                                                 Solid block
    2 - 199                                           Light sources, so every light ID returned by GetVoxelIDs must stay in here
    200 - 4095 (255 is bedrock)                       Tints and other special IDs, GetVoxelIDs must never return 4096 or more
    ITEM_LIGHT_VOXEL_OFFSET + 2..199 (4098 - 4295)    Item light, a light source ID plus the offset
    4296 - 8191                                       unused
    ENTITY_LIGHT_VOXEL_OFFSET + 2..199 (8194 - 8391)  Entity light, a light source ID plus the offset
    8392 - 16383                                      unused
    Bit 14 (16384)                                    voxelStampBit
    Bit 15 (32768)                                    Colorwheel geometry flag, the ID is stored in the lower 14 bits
    */
    int GetVoxelIDs(int mat) {
        /* These return IDs must be consistent across the following files:
        "lightVoxelization.glsl", "blocklightColors.glsl", "item.properties"
        The order of if-checks or block IDs don't matter. The returning IDs matter. */

        #define ALWAYS_DO_IPBR_LIGHTS

        #if defined IPBR || defined ALWAYS_DO_IPBR_LIGHTS
            #define DO_IPBR_LIGHTS
        #endif

        if (mat < 10604) {
            if (mat < 10396) {
                if (mat < 10300) {
                    if (mat < 10228) {
                        if (mat < 10076) {
                            if (mat == 10056) return  14; // Lava Cauldron
                            if (mat == 10068) return  13; // Lava
                            if (mat == 10072) return   5; // Fire
                        } else {
                            if (mat == 10076) return  27; // Soul Fire
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10216) return  62; // Crimson Stem, Crimson Hyphae
                            if (mat == 10224) return  63; // Warped Stem, Warped Hyphae
                            #endif
                        }
                    } else {
                        if (mat < 10276) {
                            if (mat == 10228) return 255; // Bedrock
                            #if defined GLOWING_ORE_ANCIENTDEBRIS && defined DO_IPBR_LIGHTS
                            if (mat == 10252) return  52; // Ancient Debris
                            #endif
                            #if defined GLOWING_ORE_IRON && defined DO_IPBR_LIGHTS
                            if (mat == 10272) return  43; // Iron Ore
                            #endif
                        } else {
                            #if defined GLOWING_ORE_IRON && defined DO_IPBR_LIGHTS
                            if (mat == 10276) return  43; // Deepslate Iron Ore
                            #endif
                            #if defined GLOWING_ORE_COPPER && defined DO_IPBR_LIGHTS
                            if (mat == 10284) return  45; // Copper Ore
                            if (mat == 10288) return  45; // Deepslate Copper Ore
                            #endif
                        }
                    }
                } else {
                    if (mat < 10340) {
                        if (mat < 10320) {
                            #if defined GLOWING_ORE_GOLD && defined DO_IPBR_LIGHTS
                            if (mat == 10300) return  44; // Gold Ore
                            if (mat == 10304) return  44; // Deepslate Gold Ore
                            #endif
                            #if defined GLOWING_ORE_NETHERGOLD && defined DO_IPBR_LIGHTS
                            if (mat == 10308) return  50; // Nether Gold Ore
                            #endif
                        } else {
                            #if defined GLOWING_ORE_DIAMOND && defined DO_IPBR_LIGHTS
                            if (mat == 10320) return  48; // Diamond Ore
                            if (mat == 10324) return  48; // Deepslate Diamond Ore
                            #endif
                            if (mat == 10332) return  36; // Amethyst Cluster, Amethyst Buds
                        }
                    } else {
                        if (mat < 10356) {
                            #if defined GLOWING_ORE_EMERALD && defined DO_IPBR_LIGHTS
                            if (mat == 10340) return  47; // Emerald Ore
                            if (mat == 10344) return  47; // Deepslate Emerald Ore
                            #endif
                            #if defined EMISSIVE_LAPIS_BLOCK && defined DO_IPBR_LIGHTS
                            if (mat == 10352) return  42; // Lapis Block
                            #endif
                        } else {
                            #if defined GLOWING_ORE_LAPIS && defined DO_IPBR_LIGHTS
                            if (mat == 10356) return  46; // Lapis Ore
                            if (mat == 10360) return  46; // Deepslate Lapis Ore
                            #endif
                            #if defined GLOWING_ORE_NETHERQUARTZ && defined DO_IPBR_LIGHTS
                            if (mat == 10368) return  49; // Nether Quartz Ore
                            #endif
                        }
                    }
                }
            } else {
                if (mat < 10516) {
                    if (mat < 10476) {
                        if (mat < 10448) {
                            if (mat == 10396) return  11; // Jack o'Lantern
                            if (mat == 10404) return   6; // Sea Pickle:Waterlogged
                            if (mat == 10412) return  10; // Glowstone
                        } else {
                            if (mat == 10448) return  18; // Sea Lantern
                            if (mat == 10452) return  37; // Magma Block
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10456) return  60; // Command Block
                            #endif
                        }
                    } else {
                        if (mat < 10500) {
                            if (mat == 10476) return  26; // Crying Obsidian
                            #if defined GLOWING_ORE_GILDEDBLACKSTONE && defined DO_IPBR_LIGHTS
                            if (mat == 10484) return  51; // Gilded Blackstone
                            #endif
                            if (mat == 10496) return   2; // Torch
                        } else {
                            if (mat == 10500) return   3; // End Rod
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10508) return  39; // Chorus Flower:Alive
                            if (mat == 10512) return  39; // Chorus Flower:Dead
                            #endif
                        }
                    }
                } else {
                    if (mat < 10564) {
                        if (mat < 10548) {
                            if (mat == 10516) return  21; // Furnace:Lit
                            if (mat == 10528) return  28; // Soul Torch
                            if (mat == 10544) return  34; // Glow Lichen
                        } else {
                            if (mat == 10548) return  33; // Enchanting Table
                            if (mat == 10556) return  58; // End Portal Frame:Active
                            if (mat == 10560) return  12; // Lantern
                        }
                    } else {
                        if (mat < 10580) {
                            if (mat == 10564) return  29; // Soul Lantern
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10572) return  38; // Dragon Egg
                            #endif
                            if (mat == 10576) return  22; // Smoker:Lit
                        } else {
                            if (mat == 10580) return  23; // Blast Furnace:Lit
                            if (mat == 10592) return  17; // Respawn Anchor:Lit
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10596) return  66; // Redstone Wire:Lit
                            #endif
                        }
                    }
                }
            }
        } else {
            if (mat < 10788) {
                if (mat < 10656) {
                    if (mat < 10632) {
                        if (mat < 10616) {
                            if (mat == 10604) return  35; // Redstone Torch
                            #if defined EMISSIVE_REDSTONE_BLOCK && defined DO_IPBR_LIGHTS
                            if (mat == 10608) return  41; // Redstone Block
                            #endif
                            #if defined GLOWING_ORE_REDSTONE && defined DO_IPBR_LIGHTS
                            if (mat == 10612) return  32; // Redstone Ore:Unlit
                            #endif
                        } else {
                            if (mat == 10616) return  31; // Redstone Ore:Lit
                            #if defined GLOWING_ORE_REDSTONE && defined DO_IPBR_LIGHTS
                            if (mat == 10620) return  32; // Deepslate Redstone Ore:Unlit
                            #endif
                            if (mat == 10624) return  31; // Deepslate Redstone Ore:Lit
                        }
                    } else {
                        if (mat < 10646) {
                            if (mat == 10632) return  20; // Cave Vines:With Glow Berries
                            if (mat == 10640) return  16; // Redstone Lamp:Lit
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10644) return  67; // Repeater:Lit, Comparator:Lit
                            #endif
                        } else {
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10646) return  66; // Comparator:Unlit:Subtract
                            #endif
                            if (mat == 10648) return  19; // Shroomlight
                            if (mat == 10652) return  15; // Campfire:Lit
                        }
                    }
                } else {
                    if (mat < 10704) {
                        if (mat < 10688) {
                            if (mat == 10656) return  30; // Soul Campfire:Lit
                            if (mat == 10680) return   7; // Ochre Froglight
                            if (mat == 10684) return   8; // Verdant Froglight
                        } else {
                            if (mat == 10688) return   9; // Pearlescent Froglight
                            if (mat == 10696) return  57; // Sculk, Sculk Catalyst
                            if (mat == 10698) return  57; // Sculk Vein, Sculk Sensor:Unlit
                            if (mat == 10700) return  57; // Sculk Shrieker
                        }
                    } else {
                        if (mat < 10776) {
                            if (mat == 10704) return  57; // Sculk Sensor:Lit
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10708) return  53; // Spawner
                            if (mat == 10736) return  64; // Structure Block, Jigsaw Block, Test Block, Test Instance Block
                            if (mat == 10768) return  40; // Torchflower
                            if (mat == 10772) return  40; // Potted Torchflower
                            #endif
                        } else {
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10776) return  61; // Warped Fungus, Crimson Fungus
                            if (mat == 10780) return  61; // Potted Warped Fungus, Potted Crimson Fungus
                            #endif
                            if (mat == 10784) return  36; // Calibrated Sculk Sensor:Unlit
                        }
                    }
                }
            } else {
                if (mat < 10980) {
                    if (mat < 10876) {
                        if (mat < 10856) {
                            if (mat == 10788) return  36; // Calibrated Sculk Sensor:Lit
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10836) return  40; // Brewing Stand
                            #endif
                            if (mat == 10852) return  55; // Copper Bulb:BrighterOnes:Lit
                        } else {
                            if (mat == 10856) return  56; // Copper Bulb:DimmerOnes:Lit
                            if (mat == 10868) return  54; // Trial Spawner:NotOminous:Active, Vault:NotOminous:Active
                            if (mat == 10872) return  68; // Vault:Inactive
                        }
                    } else {
                        if (mat < 10948) {
                            if (mat == 10876) return  69; // Trial Spawner:Ominous:Active, Vault:Ominous:Active
                            #ifdef DO_IPBR_LIGHTS
                            if (mat == 10884) return  65; // Weeping Vines Plant
                            #endif
                            #ifndef COLORED_CANDLE_LIGHT
                            if (mat >= 10900 && mat <= 10922) return 24; // Standard Candles:Lit
                            #else
                            if (mat == 10900) return  24; // Standard Candles:Lit
                            if (mat == 10902) return  70; // Red Candles:Lit
                            if (mat == 10904) return  71; // Orange Candles:Lit
                            if (mat == 10906) return  72; // Yellow Candles:Lit
                            if (mat == 10908) return  73; // Lime Candles:Lit
                            if (mat == 10910) return  74; // Green Candles:Lit
                            if (mat == 10912) return  75; // Cyan Candles:Lit
                            if (mat == 10914) return  76; // Light Blue Candles:Lit
                            if (mat == 10916) return  77; // Blue Candles:Lit
                            if (mat == 10918) return  78; // Purple Candles:Lit
                            if (mat == 10920) return  79; // Magenta Candles:Lit
                            if (mat == 10922) return  80; // Pink Candles:Lit
                            #endif
                        } else {
                            if (mat == 10948) return  82; // Creaking Heart: Active
                            if (mat == 10972) return  83; // Firefly Bush
                            if (mat == 10976) return  81; // Open Eyeblossom
                        }
                    }
                } else {
                    if (mat < 31000) {
                        if (mat < 30012) {
                            if (mat == 10980) return  81; // Potted Open Eyeblossom
                            if (abs(mat - 10986) <= 2) return 84; // Copper Torch, Copper Lantern
                            if (mat == 11012) return  97; // Ice Crystal
                            if (mat == 30008) return 254; // Tinted Glass
                        } else {
                            if (mat == 30012) return 213; // Slime Block
                            if (mat == 30016) return 201; // Honey Block
                            if (mat == 30020) return  25; // Nether Portal
                        }
                    } else {
                        if (mat < 32008) {
                            if (mat >= 31000 && mat < 32000) return 200 + (mat - 31000) / 2; // Stained Glass+
                            if (mat == 32004) return 216; // Ice
                        } else {
                            if (mat == 32008) return 217; // Glass
                            if (mat == 32012) return 218; // Glass Pane
                            if (mat == 32016) return   4; // Beacon
                        }
                    }
                }
            }
        }

        return 1; // Standard Block
    }

    #if defined SHADOW && defined VERTEX_SHADER
        // A source behind the player hasn't lit its brick yet, so the light flags alone would skip it as dark
        void MarkLightSourceBrick(ivec3 storagePos) {
            ivec3 storageBrick = storagePos >> 3;
            imageStore(actBrick_img, GetBrickFlagTexel(storageBrick, actLayerLightSource), uvec4(1u));
        }

        void MarkNonDeterministicLightSource(ivec3 voxelPos) {
            ivec3 storagePos = VoxelToLightStorage(voxelPos, GetCurrentLightStorageOffset());
            MarkLightSourceBrick(storagePos);
            MarkConflictingBrick(storagePos);
        }

        void UpdateVoxelMap(int mat) {
            if (mat == 32000 // Water
                || mat < 30000 && mat % 2 == 1 // Non-solid terrain
                || mat < 10000 // Block entities or unknown blocks that we treat as non-solid
            ) return;

            vec3 modelPos = gl_Vertex.xyz + at_midBlock.xyz / 64.0;
            vec3 viewPos = transform(gl_ModelViewMatrix, modelPos);
            vec3 scenePos = transform(shadowModelViewInverse, viewPos);
            vec3 voxelPos = SceneToVoxel(scenePos);

            if (CheckInsideVoxelVolume(voxelPos)) {
                int voxelData = GetVoxelIDs(mat);
                ivec3 storagePos = VoxelToLightStorage(ivec3(voxelPos), GetCurrentLightStorageOffset());
                if (uint(voxelData - 2) < 198u) MarkLightSourceBrick(storagePos);

                #if defined GBUFFERS_COLORWHEEL || defined SHADOW_COLORWHEEL
                    voxelData = voxelData | 32768;
                #endif

                uint previous = VoxelMapAtomicExchange(ivec3(voxelPos), uint(voxelData));
                if (previous == 0u) HashVoxelWrite(storagePos, uint(voxelData));
                else if (previous != uint(voxelData)) MarkConflictingBrick(storagePos);
            }
        }
    #endif

#endif //INCLUDE_VOXELIZATION
