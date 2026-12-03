void AddSpecialLightDetail(inout vec3 light, vec3 albedo, float emission) {
	vec3 lightM = max(light, vec3(0.0));
	lightM /= (0.2 + 0.8 * GetLuminance(lightM));
	lightM *= (1.0 / (1.0 + emission)) * 0.22;
	light *= 0.9;
	light += pow2(lightM / (albedo + 0.1));
}

vec3 blocklightCol = vec3(0.1775, 0.104, 0.077) * vec3(XLIGHT_R, XLIGHT_G, XLIGHT_B);

vec3 fireSpecialLightColorBase = vec3(2.25, 0.83, 0.27) * 3.7;
#if ACT_FIRE_COLOR_WARMNESS == 100
	vec3 fireSpecialLightColor = fireSpecialLightColorBase;
#elif ACT_FIRE_COLOR_WARMNESS < 100
	vec3 fireSpecialLightColor = mix(blocklightCol * 25.0, fireSpecialLightColorBase, float(ACT_FIRE_COLOR_WARMNESS) * 0.01);
#elif ACT_FIRE_COLOR_WARMNESS > 100
	vec3 fireSpecialLightColor = mix(fireSpecialLightColorBase, vec3(1.0, 0.2, 0.0) * 8.0, float(ACT_FIRE_COLOR_WARMNESS - 100) * 0.01);
#endif

vec3 lavaSpecialLightColor = vec3(3.25, 0.9, 0.2) * 3.9;
vec3 netherPortalSpecialLightColor = vec3(1.8, 0.4, 2.2) * 0.8;
vec3 redstoneSpecialLightColor = vec3(4.0, 0.1, 0.1);
vec4 soulFireSpecialColor = vec4(vec3(0.3, 2.0, 2.2) * 1.0, 0.3);
float candleColorMult = 2.0;
float candleExtraLight = 0.004;

vec4 GetSpecialBlocklightColor(int mat) {
	/* Please note that these colors do not determine the intensity of the
	final light. Instead; higher values of color change how long the color
	will travel, and also how dominant it will be next to other colors.*/
	/* Additional feature: An alpha value bigger than 0 will make that
	block cast extra light regardless of the vanilla lightmap. Use this
	with caution though because our floodfill isn't as accurate as vanilla.*/

	if (mat < 50) {
		if (mat < 26) {
			if (mat < 14) {
				if (mat < 8) {
					if (mat < 5) {
						if (mat == 2) return vec4(fireSpecialLightColor * 0.9, 0.0); // Torch
						#ifndef END
							if (mat == 3) return vec4(vec3(1.0, 1.0, 1.0) * 4.0, 0.0); // End Rod - This is the base for all lights. Total value 12
						#else
							if (mat == 3) return vec4(vec3(1.25, 0.5, 1.25) * 4.0, 0.0); // End Rod in the End dimension
						#endif
						if (mat == 4) return vec4(vec3(0.7, 1.5, 2.0) * 3.0, 0.0); // Beacon
					} else {
						if (mat == 5) return vec4(fireSpecialLightColor, 0.0); // Fire, Entity Flame, Blaze
						if (mat == 6) return vec4(vec3(0.7, 1.5, 1.5) * 1.7, 0.0); // Sea Pickle:Waterlogged
						if (mat == 7) return vec4(vec3(1.1, 0.85, 0.35) * 5.0, 0.0); // Ochre Froglight
					}
				} else {
					if (mat < 11) {
						if (mat == 8) return vec4(vec3(0.6, 1.3, 0.6) * 4.5, 0.0); // Verdant Froglight
						if (mat == 9) return vec4(vec3(1.1, 0.5, 0.9) * 4.5, 0.0); // Pearlescent Froglight
						if (mat == 10) return vec4(vec3(1.7, 0.9, 0.4) * 4.0, 0.0); // Glowstone
					} else {
						if (mat == 11) return vec4(fireSpecialLightColor, 0.0); // Jack o'Lantern
						if (mat == 12) return vec4(fireSpecialLightColor, 0.0); // Lantern
						if (mat == 13) return vec4(lavaSpecialLightColor, 0.8); // Lava
					}
				}
			} else {
				if (mat < 20) {
					if (mat < 17) {
						if (mat == 14) return vec4(lavaSpecialLightColor, 0.0); // Lava Cauldron
						if (mat == 15) return vec4(fireSpecialLightColor, 0.0); // Campfire:Lit
						if (mat == 16) return vec4(vec3(1.7, 0.9, 0.4) * 4.0, 0.0); // Redstone Lamp:Lit
					} else {
						if (mat == 17) return vec4(vec3(1.7, 0.9, 0.4) * 2.0, 0.0); // Respawn Anchor:Lit
						if (mat == 18) return vec4(vec3(1.0, 1.25, 1.5) * 3.4, 0.0); // Sea Lantern
						if (mat == 19) return vec4(vec3(3.0, 0.9, 0.2) * 3.0, 0.0); // Shroomlight
					}
				} else {
					if (mat < 23) {
						if (mat == 20) return vec4(vec3(2.3, 0.9, 0.2) * 3.4, 0.0); // Cave Vines:With Glow Berries
						if (mat == 21) return vec4(fireSpecialLightColor * 0.7, 0.0); // Furnace:Lit
						if (mat == 22) return vec4(fireSpecialLightColor * 0.7, 0.0); // Smoker:Lit
					} else {
						if (mat == 23) return vec4(fireSpecialLightColor * 0.7, 0.0); // Blast Furnace:Lit
						if (mat == 24) return vec4(fireSpecialLightColor * 0.25 * candleColorMult, candleExtraLight); // Standard Candles:Lit, Magma Cube
						if (mat == 25) return vec4(netherPortalSpecialLightColor * 2.0, 0.4); // Nether Portal
					}
				}
			}
		} else {
			if (mat < 38) {
				if (mat < 32) {
					if (mat < 29) {
						if (mat == 26) return vec4(netherPortalSpecialLightColor, 0.0); // Crying Obsidian
						if (mat == 27) return soulFireSpecialColor; // Soul Fire
						if (mat == 28) return soulFireSpecialColor; // Soul Torch
					} else {
						if (mat == 29) return soulFireSpecialColor; // Soul Lantern
						if (mat == 30) return soulFireSpecialColor; // Soul Campfire:Lit
						if (mat == 31) return vec4(redstoneSpecialLightColor * 0.5, 0.1); // Redstone Ores:Lit
					}
				} else {
					if (mat < 35) {
						#ifdef GLOWING_ORE_REDSTONE
							if (mat == 32) return vec4(redstoneSpecialLightColor * 0.3, 0.1) * GLOWING_ORE_MULT; // Redstone Ores:Unlit
						#endif
						if (mat == 33) return vec4(vec3(1.4, 1.1, 0.5), 0.05); // Enchanting Table
						#if GLOWING_LICHEN > 0
							if (mat == 34) return vec4(vec3(0.8, 1.1, 1.1), 0.1); // Glow Lichen with IntegratedPBR
						#else
							if (mat == 34) return vec4(vec3(0.4, 0.55, 0.55), 0.0); // Glow Lichen vanilla
						#endif
					} else {
						if (mat == 35) return vec4(redstoneSpecialLightColor * 0.4, 0.0); // Redstone Torch
						if (mat == 36) return vec4(vec3(0.325, 0.15, 0.425) * 2.0, 0.05); // Amethyst Cluster, Amethyst Buds, Calibrated Sculk Sensor
						if (mat == 37) return vec4(lavaSpecialLightColor * 0.1, 0.1); // Magma Block
					}
				}
			} else {
				if (mat < 44) {
					if (mat < 41) {
						if (mat == 38) return vec4(vec3(2.0, 0.5, 1.5) * 0.3, 0.1); // Dragon Egg
						if (mat == 39) return vec4(vec3(2.0, 1.0, 1.5) * 0.25, 0.1); // Chorus Flower
						if (mat == 40) return vec4(vec3(2.5, 1.2, 0.4) * 0.1, 0.05); // Brewing Stand, Spectral Arrow, Torchflower
					} else {
						#ifdef EMISSIVE_REDSTONE_BLOCK
							if (mat == 41) return vec4(redstoneSpecialLightColor * 0.4, 0.15); // Redstone Block
						#endif
						#ifdef EMISSIVE_LAPIS_BLOCK
							if (mat == 42) return vec4(vec3(0.75, 0.75, 3.0) * 0.277, 0.15); // Lapis Block
						#endif
						#ifdef GLOWING_ORE_IRON
							if (mat == 43) return vec4(vec3(1.7, 0.9, 0.4) * 0.45, 0.05) * GLOWING_ORE_MULT; // Iron Ores
						#endif
					}
				} else {
					if (mat < 47) {
						#ifdef GLOWING_ORE_GOLD
							if (mat == 44) return vec4(vec3(1.7, 1.1, 0.2) * 0.45, 0.1) * GLOWING_ORE_MULT; // Gold Ores
						#endif
						#ifdef GLOWING_ORE_COPPER
							if (mat == 45) return vec4(vec3(1.7, 0.8, 0.4) * 0.45, 0.05) * GLOWING_ORE_MULT; // Copper Ores
						#endif
						#ifdef GLOWING_ORE_LAPIS
							if (mat == 46) return vec4(vec3(0.75, 0.75, 3.0) * 0.2, 0.1) * GLOWING_ORE_MULT; // Lapis Ores
						#endif
					} else {
						#ifdef GLOWING_ORE_EMERALD
							if (mat == 47) return vec4(vec3(0.5, 3.5, 0.5) * 0.3, 0.1) * GLOWING_ORE_MULT; // Emerald Ores
						#endif
						#ifdef GLOWING_ORE_DIAMOND
							if (mat == 48) return vec4(vec3(0.5, 2.0, 2.0) * 0.4, 0.15) * GLOWING_ORE_MULT; // Diamond Ores
						#ifdef GLOWING_ORE_NETHERQUARTZ
						#endif
							if (mat == 49) return vec4(vec3(1.5, 1.5, 1.5) * 0.3, 0.05) * GLOWING_ORE_MULT; // Nether Quartz Ore
						#endif
					}
				}
			}
		}
	} else {
		if (mat < 74) {
			if (mat < 62) {
				if (mat < 56) {
					if (mat < 53) {
						#ifdef GLOWING_ORE_NETHERGOLD
							if (mat == 50) return vec4(vec3(1.7, 1.1, 0.2) * 0.45, 0.05) * GLOWING_ORE_MULT; // Nether Gold Ore
						#endif
						#ifdef GLOWING_ORE_GILDEDBLACKSTONE
							if (mat == 51) return vec4(vec3(1.7, 1.1, 0.2) * 0.45, 0.05); // Gilded Blackstone
						#endif
						#ifdef GLOWING_ORE_ANCIENTDEBRIS
							if (mat == 52) return vec4(vec3(1.8, 0.8, 0.4) * 0.6, 0.15); // Ancient Debris
						#endif
					} else {
						if (mat == 53) return vec4(vec3(1.4, 0.2, 1.4) * 0.3, 0.15); // Spawner, End Crystal Item
						if (mat == 54) return vec4(vec3(3.1, 1.1, 0.3) * 1.0, 0.1); // Trial Spawner:NotOminous:Active, Vault:NotOminous:Active
						if (mat == 55) return vec4(vec3(1.7, 0.9, 0.4) * 4.0, 0.0); // Copper Bulb:BrighterOnes:Lit
					}
				} else {
					if (mat < 59) {
						if (mat == 56) return vec4(vec3(1.7, 0.9, 0.4) * 2.0, 0.0); // Copper Bulb:DimmerOnes:Lit
						if (mat == 57) return vec4(vec3(0.1, 0.3, 0.4) * 0.5, 0.0005); // Sculk++
						if (mat == 58) return vec4(vec3(0.0, 1.4, 1.4) * 4.0, 0.15); // End Portal Frame:Active
					} else {
						if (mat == 59) return vec4(0.0); // Bedrock
						if (mat == 60) return vec4(vec3(3.1, 1.1, 0.3) * 0.08, 0.1); // Command Block
						if (mat == 61) return vec4(vec3(3.0, 0.9, 0.2) * 0.08, 0.0125); // Warped Fungus, Crimson Fungus
					}
				}
			} else {
				if (mat < 68) {
					if (mat < 65) {
						if (mat == 62) return vec4(vec3(3.5, 0.6, 0.4) * 0.3, 0.1); // Crimson Stem, Crimson Hyphae
						if (mat == 63) return vec4(vec3(0.3, 1.9, 1.5) * 0.3, 0.1); // Warped Stem, Warped Hyphae
						if (mat == 64) return vec4(vec3(1.0, 1.0, 1.0) * 0.45, 0.15); // Structure Block, Jigsaw Block, Test Block, Test Instance Block, Vex, Allay
					} else {
						if (mat == 65) return vec4(vec3(3.0, 0.9, 0.2) * 0.08, 0.0125); // Weeping Vines Plant
						if (mat == 66) return vec4(redstoneSpecialLightColor * 0.05, 0.002); // Redstone Wire:Lit, Comparator:Unlit:Subtract
						if (mat == 67) return vec4(redstoneSpecialLightColor * 0.08, 0.0125); // Repeater:Lit, Comparator:Lit
					}
				} else {
					if (mat < 71) {
						if (mat == 68) return vec4(vec3(0.25), 0.001); // Vault:Inactive, Stray, Bogged, Parched, Zombie Nautilus
						if (mat == 69) return vec4(vec3(1.3, 1.6, 1.6) * 1.0, 0.1); // Trial Spawner:Ominous:Active, Vault:Ominous:Active
						if (mat == 70) return vec4(vec3(1.0, 0.1, 0.1) * candleColorMult, candleExtraLight); // Red Candles:Lit
					} else {
						if (mat == 71) return vec4(vec3(1.0, 0.4, 0.1) * candleColorMult, candleExtraLight); // Orange Candles:Lit
						if (mat == 72) return vec4(vec3(1.0, 1.0, 0.1) * candleColorMult, candleExtraLight); // Yellow Candles:Lit
						if (mat == 73) return vec4(vec3(0.1, 1.0, 0.1) * candleColorMult, candleExtraLight); // Lime Candles:Lit
					}
				}
			}
		} else {
			if (mat < 86) {
				if (mat < 80) {
					if (mat < 77) {
						if (mat == 74) return vec4(vec3(0.3, 1.0, 0.3) * candleColorMult, candleExtraLight); // Green Candles:Lit
						if (mat == 75) return vec4(vec3(0.3, 0.8, 1.0) * candleColorMult, candleExtraLight); // Cyan Candles:Lit
						if (mat == 76) return vec4(vec3(0.5, 0.65, 1.0) * candleColorMult, candleExtraLight); // Light Blue Candles:Lit
					} else {
						if (mat == 77) return vec4(vec3(0.1, 0.15, 1.0) * candleColorMult, candleExtraLight); // Blue Candles:Lit
						if (mat == 78) return vec4(vec3(0.7, 0.3, 1.0) * candleColorMult, candleExtraLight); // Purple Candles:Lit
						if (mat == 79) return vec4(vec3(1.0, 0.1, 1.0) * candleColorMult, candleExtraLight); // Magenta Candles:Lit
					}
				} else {
					if (mat < 83) {
						if (mat == 80) return vec4(vec3(1.0, 0.4, 1.0) * candleColorMult, candleExtraLight); // Pink Candles:Lit
						if (mat == 81) return vec4(vec3(2.8, 1.1, 0.2) * 0.08, 0.0125); // Open Eyeblossom, Copper Golem
						if (mat == 82) return vec4(vec3(2.8, 1.1, 0.2) * 0.3, 0.05); // Creaking Heart: Active
					} else {
						if (mat == 83) return vec4(vec3(1.6, 1.6, 0.7) * 0.3, 0.05); // Firefly Bush
						if (mat == 84) return vec4(vec3(0.7, 1.35, 0.8) * 3.9, 0.0); // Copper Torch, Copper Lantern
						if (mat == 85) return vec4(vec3(1.0, 1.5, 1.5) * 1.0, 0.2); // Trident, Drowned, Glow Squid
					}
				}
			} else {
				if (mat < 92) {
					if (mat < 89) {
						if (mat == 86) return vec4(vec3(1.5, 1.5, 0.7) * 0.5, 0.175); // Experience Orb, Bottle o' Enchanting
						#if defined END && COLORED_LIGHTING_INTERNAL > 200 && (MC_VERSION >= 12106 || defined IRIS_ADDITIONS_UNIFORM_HEAVY_FOG)
							if (mat == 87) return vec4(vec3(1.0, 0.3, 0.8) * (heavyFog ? 50.0 : 5.0), 0.0); // End Crystal that can get bright and foggy
						#else
							if (mat == 87) return vec4(vec3(1.0, 0.3, 0.8) * 5.0, 0.0); // End Crystal regular
						#endif
						if (mat == 88) return vec4(vec3(2.8, 1.1, 0.2) * 0.08, 0.001); // Creaking
					} else {
						if (mat == 89) return vec4(vec3(2.0, 0.5, 1.5) * 0.4, 0.0); // Enderman
						if (mat == 90) return vec4(vec3(0.0, 1.4, 1.4) * 0.5, 0.001); // Eye of Ender
						if (mat == 91) return vec4(vec3(0.45, 1.75, 3.0) * 0.7, 0.0); // Charged Creeper
					}
				} else {
					if (mat < 95) {
						if (mat == 92) return vec4(vec3(0.5, 1.4, 1.4) * 0.4, 0.001); // Glow Ink Sac
						if (mat == 93) return vec4(fireSpecialLightColor * 0.005, 0.2); // Blaze Rod, Blaze Powder
						if (mat == 94) return vec4(vec3(1.7, 0.9, 0.4) * 0.02, 0.2); // Glowstone Dust
					} else {
						if (mat == 95) return vec4(vec3(1.0, 1.25, 1.5) * 0.017, 0.2); // Prismarine Crystals
						if (mat == 96) return vec4(vec3(1.0, 1.0, 1.0) * 0.02, 0.2); // Nether Star
						if (mat == 97) return vec4(vec3(0.15, 0.28, 0.425) * 2.0, 0.1); // Ice Crystal
					}
				}
			}
		}
	}

	return vec4(blocklightCol * 20.0, 0.0);
}

vec3[] specialTintColor = vec3[](
	// 200: White
	vec3(1.0),
	// 201: Orange
	vec3(1.0, 0.3, 0.1),
	// 202: Magenta
	vec3(1.0, 0.1, 1.0),
	// 203: Light Blue
	vec3(0.5, 0.65, 1.0),
	// 204: Yellow
	vec3(1.0, 1.0, 0.1),
	// 205: Lime
	vec3(0.1, 1.0, 0.1),
	// 206: Pink
	vec3(1.0, 0.4, 1.0),
	// 207: Gray
	vec3(1.0),
	// 208: Light Gray
	vec3(1.0),
	// 209: Cyan
	vec3(0.3, 0.8, 1.0),
	// 210: Purple
	vec3(0.7, 0.3, 1.0),
	// 211: Blue
	vec3(0.1, 0.15, 1.0),
	// 212: Brown
	vec3(1.0, 0.75, 0.5),
	// 213: Green
	vec3(0.3, 1.0, 0.3),
	// 214: Red
	vec3(1.0, 0.1, 0.1),
	// 215: Black
	vec3(1.0),
	// 216: Ice
	vec3(0.5, 0.65, 1.0),
	// 217: Glass
	vec3(1.0),
	// 218: Glass Pane
	vec3(1.0),
	// 219++
	vec3(0.0)
);
