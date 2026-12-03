/////////////////////////////////////
// Complementary Shaders by EminGT //
/////////////////////////////////////

//Common//
#include "/lib/common.glsl"

//////////Begin ACT Voxel Clear//////////Begin ACT Voxel Clear//////////Begin ACT Voxel Clear//////////

// Only clears bricks whose voxels changed. The ones we keep read as air until they're rewritten, see voxelStampBit.

#if COLORED_LIGHTING_INTERNAL > 0
    #define ACT_VOXEL_CLEAR

    layout (local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
    const ivec3 workGroups = ivec3(4096, 1, 1);

    //Common Variables//
    layout(r32ui) writeonly uniform uimage3D voxel_img;
    writeonly uniform image3D floodfill_img;
    writeonly uniform image3D floodfill_img_copy;
    layout(r16ui) writeonly uniform uimage3D actBrick_img;

    //Includes//
    #include "/lib/voxelization/lightVoxelization.glsl"

    //Program//
    void main() {
        int lastFrameParity = 1 - int(framemod2);
        // Iris wraps frameCounter at 720720 and frameTimeCounter at one hour.
        // It also resets both when it makes another dimension's pipeline, so the counter can repeat and we check the time too
        float expectedTime = uintBitsToFloat(actState[actLastFrameTimeWord]) + frameTime;
        if (expectedTime >= 3600.0) expectedTime = 0.0;
        bool resetHistory = actState[actLastFrameWord] != (frameCounter == 0 ? 720720u : uint(frameCounter))
                         || abs(expectedTime - frameTimeCounter) > 0.001;
        ivec3 cameraBlock = cameraPositionBestInt;
        #ifdef ACT_TRACK_CAMERA_DELTA
            if (!resetHistory) cameraBlock = GetHistoryCameraBlock(1) + (cameraPositionBestInt - previousCameraPositionBestInt);
        #endif
        if (all(equal(gl_GlobalInvocationID, uvec3(0u)))) {
            SetHistoryCameraBlock(cameraBlock);
            actState[actHistoryLengthWord] = resetHistory ? 0u : min(actState[actHistoryLengthWord] + 1u, 3u);
            if (resetHistory) {
                for (uint slot = 0u; slot < 2u; slot++) {
                    actState[slot] = 0u;
                    actState[actClearCountWord + slot] = 0u;
                }
            }
        }
        uint entries = resetHistory ? volumeBrickCount : min(actState[actClearCountWord + uint(lastFrameParity)], volumeBrickCount);
        ivec3 storageOffset = resetHistory ? ivec3(0) : GetLightStorageOffset(GetHistoryCameraBlock(1));
        bool cameraMoved = cameraBlock != GetHistoryCameraBlock(1);

        for (uint entry = gl_WorkGroupID.x; entry < entries; entry += gl_NumWorkGroups.x) {
            uint clearEntry = resetHistory ? 0u : actState[GetClearListIndex(entry)];
            ivec3 storageBrick = resetHistory ? LinearIndexToBrick(entry) : UnpackBrick(clearEntry);
            bool clearVoxels = resetHistory || cameraMoved || (clearEntry & actClearVoxelsBit) != 0u;

            if (resetHistory && gl_LocalInvocationIndex == 0u) {
                for (int slot = 0; slot < 2; slot++) ClearBrickHash(storageBrick, slot);
                for (int layer = 0; layer < 4; layer++) imageStore(actBrick_img, GetBrickFlagTexel(storageBrick, layer), uvec4(0u));
            }
            for (int z = 0; z < 8; z++) {
                ivec3 storagePos = storageBrick * 8 + ivec3(gl_LocalInvocationID.xy, z);
                if (clearVoxels) imageStore(voxel_img, GetVoxelMapTexel(LightStorageToVoxel(storagePos, storageOffset)), uvec4(0u));
                if (resetHistory) {
                    imageStore(floodfill_img, storagePos, vec4(0.0));
                    imageStore(floodfill_img_copy, storagePos, vec4(0.0));
                }
            }
        }
    }
#else
    layout (local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
    const ivec3 workGroups = ivec3(1, 1, 1);

    void main() {}
#endif
