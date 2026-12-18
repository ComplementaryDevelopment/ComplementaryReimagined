vec4 sampleBlurFilteredReflection(vec3 centerNormal, vec3 nViewPos, float dither, float z0) {
    const float spatialFactor = 2.5; // higher = smoother in space
    const float spatialFactorM = 2.0 * spatialFactor * spatialFactor;

    vec4 sum = vec4(0.0);
    float weightSum = 0.0;
    vec2 texelSize = (3.0 + 6.0 * dither) / view; // 1 pixel range doesn't seem to be enough to smooth things out

    #ifdef SMOOTHNESS_AFFECTED_REF_BLUR
        vec3 texture6 = texelFetch(colortex6, texelCoord, 0).rgb;
        float smoothnessD = texture6.r;
        texelSize *= 1.0 - 0.75 * pow2(pow2(pow2(smoothnessD)));
    #endif

    #ifdef REFLECTION_BLUR_DEPTH_CHECK
        float linearZ0 = GetLinearDepth(z0);

        vec3 normalM = mat3(gbufferModelView) * centerNormal;
        float fresnel = clamp(1.0 + dot(normalM, nViewPos), 0.0, 1.0);
        float blurDepthCheckThreshold = (2.0 + pow2(pow2(fresnel)) * 35.0) / far;
    #endif

    int k = 2;
    for (int dy = -k; dy <= k; dy++) {
        for (int dx = -k; dx <= k; dx++) {
            vec2 offset = vec2(float(dx), float(dy)) * texelSize;
            vec2 sampleCoord = texCoord + offset;

            // Check geometry in one branch before fetching the reflection color.
            vec4 texture1Sample = texture2D(colortex1, sampleCoord);
            bool rejectSample = length(centerNormal - texture1Sample.rgb) > 0.1 + 0.075 * dither;
            #ifdef REFLECTION_BLUR_DEPTH_CHECK
                float sampleDepth = GetLinearDepth(texture2D(depthtex0, sampleCoord).r);
                rejectSample = rejectSample || abs(sampleDepth - linearZ0) > blurDepthCheckThreshold;
            #endif
            if (rejectSample) continue;

            // Spatial weight (gaussian)
            float spatialDist2 = float(dx*dx + dy*dy);
            float weight = exp(-spatialDist2 / spatialFactorM);

            vec4 sampleCol = texture2DLod(colortex7, sampleCoord, 0.0);
            sum  += sampleCol * weight;
            weightSum += weight;
        }
    }

    return sum / weightSum;
}
