/////////////////////////////////////
// Complementary Shaders by EminGT //
/////////////////////////////////////

//Common//
#include "/lib/common.glsl"

//////////Shadowcomp 1 Bricks//////////Shadowcomp 1 Bricks//////////Shadowcomp 1 Bricks//////////
#ifdef SHADOWCOMP

/* One thread per brick (8x8x8 texels).
Builds the list of bricks the floodfill actually has to compute.
We skip a brick if we already know what it would produce:
- dark: no light in or around it, no light source inside, and its voxels haven't changed.
- settled: nothing it reads has changed since this image was last written 2 frames ago, so the floodfill would just
  write back what's already there. */

layout (local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
#if COLORED_LIGHTING_INTERNAL == 128
    const ivec3 workGroups = ivec3(4, 2, 4);
#elif COLORED_LIGHTING_INTERNAL == 192
    const ivec3 workGroups = ivec3(6, 3, 6);
#elif COLORED_LIGHTING_INTERNAL == 256
    const ivec3 workGroups = ivec3(8, 4, 8);
#elif COLORED_LIGHTING_INTERNAL == 384
    const ivec3 workGroups = ivec3(12, 6, 12);
#elif COLORED_LIGHTING_INTERNAL == 512
    const ivec3 workGroups = ivec3(16, 8, 16);
#elif COLORED_LIGHTING_INTERNAL == 768
    const ivec3 workGroups = ivec3(24, 8, 24);
#elif COLORED_LIGHTING_INTERNAL == 1024
    const ivec3 workGroups = ivec3(32, 8, 32);
#else
    const ivec3 workGroups = ivec3(1, 1, 1);
#endif

#if COLORED_LIGHTING_INTERNAL > 0

//Common Variables//
layout(r16ui) uniform uimage3D actBrick_img;
shared uint groupBrickCount;
shared uint groupBrickBase;
shared uint groupClearCount;
shared uint groupClearBase;

//Includes//
#include "/lib/voxelization/lightVoxelization.glsl"
#include "/lib/voxelization/actState.glsl"

//Common Functions//
ivec3 WrapBrick(ivec3 storageBrick) {
    return (storageBrick + brickGrid) % brickGrid;
}

uint LoadBrickFlags(ivec3 storageBrick, int layer) {
    return imageLoad(actBrick_img, GetBrickFlagTexel(storageBrick, layer)).r;
}

bool HasLightNearby(ivec3 storageBrick, int layer) {
    uint flags = 0u;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                flags |= LoadBrickFlags(WrapBrick(storageBrick + ivec3(x, y, z)), layer);
            }
        }
    }
    return (flags & actFlagAnyLight) != 0u;
}

bool NeighbourFaceChanged(ivec3 storageBrick, int layer) {
    uint faces = 0u;
    for (int axis = 0; axis < 3; axis++) {
        ivec3 axisStep = ivec3(axis == 0, axis == 1, axis == 2);
        uint below = LoadBrickFlags(WrapBrick(storageBrick - axisStep), layer);
        uint above = LoadBrickFlags(WrapBrick(storageBrick + axisStep), layer);
        faces |= (below >> (actFlagFaceShift + uint(2 * axis + 1))) & 1u; // its + face
        faces |= (above >> (actFlagFaceShift + uint(2 * axis)))     & 1u; // its - face
    }
    return faces != 0u;
}

bool GetBrickVoxelOrigin(ivec3 storageBrick, ivec3 cameraBlock, out ivec3 lo) {
    lo = LightStorageToVoxel(storageBrick * 8, GetLightStorageOffset(cameraBlock));
    return all(lessThan(lo + 7, voxelVolumeSize));
}

bool IsBrickInterior(ivec3 storageBrick, ivec3 cameraBlock) {
    ivec3 lo;
    return GetBrickVoxelOrigin(storageBrick, cameraBlock, lo) && all(greaterThanEqual(lo, ivec3(1)))
    && all(lessThanEqual(lo + 7, voxelVolumeSize - 2));
}

ivec3 GetBrickWorldOrigin(ivec3 storageBrick, ivec3 cameraBlock) {
    return LightStorageToVoxel(storageBrick * 8, GetLightStorageOffset(cameraBlock)) + cameraBlock;
}

const uint cameraClassAllWithin = 1u;
const uint cameraClassAllBeyond = 2u;
const uint cameraClassAllCopy = 4u;
const uint cameraClassAllSpread = 8u;
const uint cameraClassAllBehind = 16u;
const uint cameraClassAllFront = 32u;

// Must match the behind player and half rate rules in shadowcomp.glsl!
uint GetBrickCameraClass(ivec3 lo, ivec3 hi, vec3 viewDirection) {
    uint cameraClass = 0u;
    ivec3 centre = voxelVolumeSize / 2;
    ivec3 nearDist = max(max(lo - centre, centre - hi), ivec3(0));
    ivec3 farDist = max(abs(lo - centre), abs(hi - centre));
    bool allBeyond = nearDist.x + nearDist.y + nearDist.z > 16;
    bool allWithin = farDist.x + farDist.y + farDist.z <= 16;
    cameraClass |= allWithin ? cameraClassAllWithin : (allBeyond ? cameraClassAllBeyond : 0u);

    int halfZ = voxelVolumeSize.z / 2;
    bool allCopy = int(framemod2) == 0 ? lo.z > halfZ : hi.z < halfZ;
    bool allSpread = int(framemod2) == 0 ? hi.z <= halfZ : lo.z >= halfZ;
    cameraClass |= allCopy ? cameraClassAllCopy : (allSpread ? cameraClassAllSpread : 0u);

    if (!allWithin) {
        bool allBehind = true, allFront = true;
        for (int i = 0; i < 8; i++) {
            vec3 posM = vec3(PickBoxCorner(lo, hi, i)) / vec3(voxelVolumeSize) - 0.5;
            float d = dot(posM, viewDirection);
            float margin = 1e-4 * length(posM);
            allBehind = allBehind && d < -margin;
            allFront = allFront && d > margin;
        }
        cameraClass |= allBehind ? cameraClassAllBehind : (allFront ? cameraClassAllFront : 0u);
    }
    return cameraClass;
}

bool IsBrickAnchored(ivec3 storageBrick, ivec3 cameras[4]) {
    ivec3 origin = GetBrickWorldOrigin(storageBrick, cameras[0]);
    for (int i = 0; i < 4; i++) {
        if (!IsBrickInterior(storageBrick, cameras[i]) || any(notEqual(GetBrickWorldOrigin(storageBrick, cameras[i]), origin))) return false;
    }
    return true;
}

bool IsBrickCameraClassStable(ivec3 storageBrick, ivec3 cameraNow, ivec3 cameraAgo2, vec3 viewNow, vec3 viewAgo2) {
    ivec3 loNow, loAgo2;
    if (!GetBrickVoxelOrigin(storageBrick, cameraNow, loNow) || !GetBrickVoxelOrigin(storageBrick, cameraAgo2, loAgo2)) return false;
    uint cameraClassNow = GetBrickCameraClass(loNow, loNow + 7, viewNow), cameraClassAgo2 = GetBrickCameraClass(loAgo2, loAgo2 + 7, viewAgo2);
    if (cameraClassNow != cameraClassAgo2) return false;
    bool distanceUniform = (cameraClassNow & (cameraClassAllWithin | cameraClassAllBeyond)) != 0u;
    bool halfRateUniform = (cameraClassNow & (cameraClassAllCopy | cameraClassAllSpread)) != 0u;
    bool behindUniform = (cameraClassNow & cameraClassAllWithin) != 0u || (cameraClassNow & (cameraClassAllBehind | cameraClassAllFront)) != 0u;
    return distanceUniform && halfRateUniform && behindUniform;
}

// A brick sitting on the wrap has texels from both ends of the volume, so we test each part on its own
bool IsBrickBehindTestStable(ivec3 lo, vec3 viewNow, vec3 viewAgo2) {
    ivec3 wrapped = ivec3(greaterThanEqual(lo + 7, voxelVolumeSize));
    for (int i = 0; i < 8; i++) {
        ivec3 side = ivec3(i & 1, (i >> 1) & 1, (i >> 2) & 1);
        if (any(greaterThan(side, wrapped))) continue;
        ivec3 partLo = lo * (1 - side);
        ivec3 partHi = min(lo + 7 - voxelVolumeSize * side, voxelVolumeSize - 1);
        uint cameraClassNow = GetBrickCameraClass(partLo, partHi, viewNow);
        if ((cameraClassNow & cameraClassAllWithin) == 0u
            && (cameraClassNow & GetBrickCameraClass(partLo, partHi, viewAgo2) & (cameraClassAllBehind | cameraClassAllFront)) == 0u) return false;
    }
    return true;
}

bool IsBrickSteady(ivec3 storageBrick, ivec3 lo, ivec3 cameras[4], vec3 viewNow, vec3 viewAgo2) {
    bool cameraBlocksEqual = cameras[0] == cameras[1] && cameras[0] == cameras[2] && cameras[0] == cameras[3];
    if (!cameraBlocksEqual) {
        return IsBrickAnchored(storageBrick, cameras)
            && IsBrickCameraClassStable(storageBrick, cameras[0], cameras[2], viewNow, viewAgo2);
    }
    #ifndef ACT_RETAIN_BEHIND_PLAYER
        if (viewNow == viewAgo2) return true;
    #endif
    return IsBrickBehindTestStable(lo, viewNow, viewAgo2);
}

const uint actStateCounterMax = 0x1FFFu;
const uint actStateFrozen = 1u << 14u;
const uint actStateStale = 1u << 15u;

bool IsBrickAnchoredNow(ivec3 storageBrick, ivec3 cameraNow, ivec3 cameraAgo1) {
    return IsBrickInterior(storageBrick, cameraNow) && IsBrickInterior(storageBrick, cameraAgo1)
        && GetBrickWorldOrigin(storageBrick, cameraNow) == GetBrickWorldOrigin(storageBrick, cameraAgo1);
}

bool FloodfillComputesWholeBrick(ivec3 storageBrick, ivec3 cameraBlock, vec3 viewDirection) {
    ivec3 lo;
    return GetBrickVoxelOrigin(storageBrick, cameraBlock, lo)
        && (GetBrickCameraClass(lo, lo + 7, viewDirection) & (cameraClassAllWithin | cameraClassAllFront)) != 0u;
}

// Storage is just world block mod volume size, so the 2x2x2 bricks at even coordinates make up a chunk section.
// Returns false if the section sits on the wrap
bool GetSectionBox(ivec3 storageBrick, ivec3 cameraNow, out vec3 boxMin, out vec3 boxMax) {
    ivec3 lo = LightStorageToVoxel(((storageBrick >> 1) << 1) * 8, GetLightStorageOffset(cameraNow));
    vec3 sceneOffset = -0.5 * vec3(voxelVolumeSize) - cameraPositionBestFract;
    boxMin = vec3(lo) + sceneOffset;
    boxMax = boxMin + 16.0;
    return all(lessThan(lo + 15, voxelVolumeSize));
}

// Iris always draws the safe zone, plus the view frustum stretched toward the light within shadowDistance.
// We only test the view frustum here, so the stretched part counts as not drawn.
bool SectionMayBeDrawn(ivec3 storageBrick, ivec3 cameraNow) {
    vec3 boxMin, boxMax;
    if (!GetSectionBox(storageBrick, cameraNow, boxMin, boxMax)) return true;

    float safeZone = safeZoneDistance + 4.0;
    if (all(lessThanEqual(boxMin, vec3(safeZone))) && all(greaterThanEqual(boxMax, vec3(-safeZone)))) return true;
    float shadowRange = shadowDistance + 4.0;
    if (any(greaterThan(boxMin, vec3(shadowRange))) || any(lessThan(boxMax, vec3(-shadowRange)))) return false;

    mat4 viewProjection = gbufferProjection * gbufferModelView;
    uint outsideAll = 63u;
    for (int i = 0; i < 8; i++) {
        vec4 clip = viewProjection * vec4(boxMin + vec3(PickBoxCorner(ivec3(-2), ivec3(18), i)), 1.0);
        uvec3 below = uvec3(lessThan(clip.xyz, vec3(-clip.w))), above = uvec3(greaterThan(clip.xyz, vec3(clip.w)));
        outsideAll &= below.x | (below.y << 1u) | (below.z << 2u) | (above.x << 3u) | (above.y << 4u) | (above.z << 5u);
    }
    return outsideAll == 0u;
}

// Sodium's draw distance is a cylinder, so we test the far corner against a circle
bool SectionSurelyDrawn(ivec3 storageBrick, ivec3 cameraNow) {
    vec3 boxMin, boxMax;
    if (!GetSectionBox(storageBrick, cameraNow, boxMin, boxMax)) return true;

    float safeZone = safeZoneDistance - 4.0;
    if (all(lessThanEqual(boxMin, vec3(safeZone))) && all(greaterThanEqual(boxMax, vec3(-safeZone)))) return true;
    vec3 farCorner = max(abs(boxMin), abs(boxMax));
    float shadowRange = shadowDistance - 4.0;
    if (dot(farCorner.xz, farCorner.xz) > shadowRange * shadowRange || farCorner.y > shadowRange) return false;

    vec4 clip = gbufferProjection * (gbufferModelView * vec4(boxMin + 8.0, 1.0));
    return all(lessThan(abs(clip.xyz), vec3(clip.w)));
}

bool SectionWroteVoxels(ivec3 storageBrick, int frameParity) {
    ivec3 sectionBrick = (storageBrick >> 1) << 1;
    for (int i = 0; i < 8; i++) {
        uint h = GetBrickHashIndex(PickBoxCorner(sectionBrick, sectionBrick + 1, i), frameParity);
        if ((actState[h] | actState[h + 1u] | actState[h + 2u]) != 0u) return true;
    }
    return false;
}

//Program//
void main() {
    ivec3 storageBrick = ivec3(gl_GlobalInvocationID);
    int frameParity = int(framemod2);
    int sourceLayer = frameParity;
    int destLayer = 1 - frameParity;
    ivec3 cameraNow = GetFloodfillCameraBlock();
    ivec3 cameraAgo1 = GetHistoryCameraBlock(1);
    ivec3 cameraAgo2 = GetHistoryCameraBlock(2);
    ivec3 cameraAgo3 = GetHistoryCameraBlock(3);
    vec3 viewNow = GetFloodfillViewDirection();
    vec3 viewAgo2 = GetHistoryViewDirection(2);

    if (gl_LocalInvocationIndex == 0u) { groupBrickCount = 0u; groupClearCount = 0u; }
    if (all(equal(gl_GlobalInvocationID, uvec3(0u)))) {
        actState[1 - frameParity] = 0u;
        SetHistoryViewDirection(viewNow);
        actState[actLastFrameWord] = uint(frameCounter) + 1u;
        actState[actLastFrameTimeWord] = floatBitsToUint(frameTimeCounter);
        actState[actClearCountWord + uint(1 - frameParity)] = 0u;
    }
    barrier();

    uint storeOnlyFrames = 0u;
    ivec3 lightSourceTexel = GetBrickFlagTexel(storageBrick, actLayerLightSource);
    bool hasLightSource = imageLoad(actBrick_img, lightSourceTexel).r != 0u;
    imageStore(actBrick_img, lightSourceTexel, uvec4(0u));
    uint destFlags = LoadBrickFlags(storageBrick, destLayer);
    bool mayHaveLight = hasLightSource || (destFlags & actFlagAnyLight) != 0u;
    ivec3 currentLo;
    bool contiguous = GetBrickVoxelOrigin(storageBrick, cameraNow, currentLo);
    ivec3 cameraDelta = cameraNow - cameraAgo1;
    #ifdef ACT_RETAIN_BEHIND_PLAYER
        if (!contiguous && cameraNow != cameraAgo1) mayHaveLight = true;
        ivec3 previousLo = currentLo + cameraDelta;
        if (contiguous && (any(lessThan(previousLo, ivec3(-1))) || any(greaterThan(previousLo + 7, voxelVolumeSize)))) mayHaveLight = true;
    #else
        // One brick of slack is fine since that still reads inside the 3x3x3 of HasLightNearby
        const int brickWidth = 8;
        ivec3 currentHi = currentLo + brickWidth - 1;
        ivec3 previousLo = currentLo * ivec3(lessThan(currentHi, voxelVolumeSize)) + cameraDelta;
        ivec3 previousHi = min(currentHi, voxelVolumeSize - 1) + cameraDelta;
        if (any(lessThan(previousLo, ivec3(-brickWidth))) ||
            any(greaterThan(previousHi, voxelVolumeSize - 1 + brickWidth))) mayHaveLight = true;
    #endif
    if (HasLightNearby(storageBrick, sourceLayer)) mayHaveLight = true;

    bool ownChanged = (LoadBrickFlags(storageBrick, sourceLayer) & actFlagAnyChange) != 0u;
    bool neighbourFaceChanged = NeighbourFaceChanged(storageBrick, sourceLayer);
    bool sourceChanged = ownChanged || neighbourFaceChanged;

    uint hashNowIndex = GetBrickHashIndex(storageBrick, frameParity), hashLastIndex = GetBrickHashIndex(storageBrick, 1 - frameParity);
    bool hashConflict = (actState[hashNowIndex + 2u] | actState[hashLastIndex + 2u]) != 0u;
    bool hashChanged = actState[hashNowIndex] != actState[hashLastIndex] || actState[hashNowIndex + 1u] != actState[hashLastIndex + 1u]
                    || hashConflict;
    bool voxelsWritten = (actState[hashNowIndex] | actState[hashNowIndex + 1u] | actState[hashNowIndex + 2u]) != 0u;
    // Also list a brick that only wrote last frame, so begin clears the voxels it dropped
    bool inClearList = voxelsWritten || (actState[hashLastIndex] | actState[hashLastIndex + 1u] | actState[hashLastIndex + 2u]) != 0u;
    uvec3 lastHash = uvec3(actState[hashLastIndex], actState[hashLastIndex + 1u], actState[hashLastIndex + 2u]);
    ClearBrickHash(storageBrick, 1 - frameParity);
    // State texel is bit 0 for voxels changed, then how many frames in a row it was only listed for light stores,
    // then the freeze bits
    ivec3 stateTexel = GetBrickFlagTexel(storageBrick, actLayerState);
    uint state = imageLoad(actBrick_img, stateTexel).r;
    bool voxelsChangedLastFrame = (state & 1u) != 0u;

    uint historyLength = actState[actHistoryLengthWord];
    // Iris skips sections that are off screen or out of shadow range, so their voxels just vanish. If we recomputed
    // them as air the light would drain and flood back when they return, so we freeze the brick's light until then.
    bool frozen = (state & actStateFrozen) != 0u, stale = (state & actStateStale) != 0u, copyLight = false;
    bool voxelsChanged = hashChanged;
    uint rememberedHashIndex = GetRememberedHashIndex(storageBrick);
    if (!frozen) {
        // Iris also skips some sections it could draw, so we freeze when the section wrote nothing unless it's for sure drawn
        bool hadVoxels = (lastHash.x | lastHash.y | lastHash.z) != 0u;
        if (historyLength >= 1u && IsBrickAnchoredNow(storageBrick, cameraNow, cameraAgo1)
            && (!SectionMayBeDrawn(storageBrick, cameraNow) || (hadVoxels && !voxelsWritten
                && !SectionSurelyDrawn(storageBrick, cameraNow) && !SectionWroteVoxels(storageBrick, frameParity)))) {
            frozen = true;
            // If the light is still moving we copy it so both images have the latest
            copyLight = sourceChanged || voxelsChangedLastFrame;
            // If it was behind the player in the last two frames it only copied light, so a change may not have spread
            bool wholeBrickComputed = historyLength >= 2u
                && FloodfillComputesWholeBrick(storageBrick, cameraAgo1, GetHistoryViewDirection(1))
                && FloodfillComputesWholeBrick(storageBrick, cameraAgo2, viewAgo2);
            bool voxelsNewerThanLight = voxelsWritten && hashChanged;
            stale = copyLight || voxelsNewerThanLight || hashConflict || !wholeBrickComputed;
            actState[rememberedHashIndex] = voxelsWritten ? actState[hashNowIndex] : lastHash.x;
            actState[rememberedHashIndex + 1u] = voxelsWritten ? actState[hashNowIndex + 1u] : lastHash.y;
        }
    } else if (!IsBrickAnchoredNow(storageBrick, cameraNow, cameraAgo1)) {
        frozen = false;
        voxelsChanged = true;
    } else if (SectionMayBeDrawn(storageBrick, cameraNow)
        && (voxelsWritten || (actState[rememberedHashIndex] | actState[rememberedHashIndex + 1u]) == 0u
            || SectionSurelyDrawn(storageBrick, cameraNow) || SectionWroteVoxels(storageBrick, frameParity))) {
        // We know it's drawn now, so a brick that lost its voxels really is empty
        frozen = false;
        voxelsChanged = stale || actState[hashNowIndex + 2u] != 0u
                     || actState[hashNowIndex] != actState[rememberedHashIndex]
                     || actState[hashNowIndex + 1u] != actState[rememberedHashIndex + 1u];
    } else {
        stale = stale || neighbourFaceChanged;
    }

    bool compute = false;
    if (frozen) {
        voxelsChanged = false;
        compute = copyLight;
    } else if (historyLength == 0u || voxelsChanged || voxelsChangedLastFrame) {
        // Even in the dark an edit can flip red between +0.0 and -0.0
        compute = true;
    } else if (mayHaveLight) {
        bool steady = historyLength >= 3u
            && IsBrickSteady(storageBrick, currentLo, ivec3[4](cameraNow, cameraAgo1, cameraAgo2, cameraAgo3), viewNow, viewAgo2);
        bool settled = steady && !sourceChanged;
        compute = !settled;
        if (compute && steady) storeOnlyFrames = min(((state >> 1u) & actStateCounterMax) + 1u, actStateCounterMax);
    }
    uint freezeBits = frozen ? actStateFrozen | (stale ? actStateStale : 0u) : 0u;
    imageStore(actBrick_img, stateTexel, uvec4((storeOnlyFrames << 1u) | (voxelsChanged ? 1u : 0u) | freezeBits));
    if (!compute) imageStore(actBrick_img, GetBrickFlagTexel(storageBrick, destLayer), uvec4(destFlags & actFlagAnyLight));

    uint listSlot = 0u, clearSlot = 0u;
    if (compute) listSlot = atomicAdd(groupBrickCount, 1u);
    if (inClearList) clearSlot = atomicAdd(groupClearCount, 1u);
    barrier();
    if (gl_LocalInvocationIndex == 0u) {
        if (groupBrickCount > 0u) groupBrickBase = atomicAdd(actState[frameParity], groupBrickCount);
        if (groupClearCount > 0u) groupClearBase = atomicAdd(actState[actClearCountWord + uint(frameParity)], groupClearCount);
    }
    barrier();
    uint listEntry = PackBrick(storageBrick) | (storeOnlyFrames >= actFlickerHoldFrames ? actFlickerHoldBit : 0u);
    if (copyLight) listEntry |= actCopyBit;
    if (compute) actState[actBrickListStart + groupBrickBase + listSlot] = listEntry;
    if (inClearList) actState[GetClearListIndex(groupClearBase + clearSlot)] = PackBrick(storageBrick) | (hashChanged ? actClearVoxelsBit : 0u);
}

#else
void main() {}
#endif

#endif
