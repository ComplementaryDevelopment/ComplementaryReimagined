/////////////////////////////////////
// Complementary Shaders by EminGT //
/////////////////////////////////////

//Common//
#include "/lib/common.glsl"

//////////Fragment Shader//////////Fragment Shader//////////Fragment Shader//////////
#ifdef FRAGMENT_SHADER

noperspective in vec2 texCoord;

#if MOTION_BLUR_EFFECT == 1 && defined MOTION_BLUR_BLOOM_FOG_FIX
    flat in vec3 upVec, sunVec;
#endif

//Pipeline Constants//
const bool colortex0MipmapEnabled = true;

//Common Variables//
float weight[7] = float[7](1.0, 6.0, 15.0, 20.0, 15.0, 6.0, 1.0);

vec2 view = vec2(viewWidth, viewHeight);
vec2 rescale = max(view / vec2(1920.0, 1080.0), vec2(1.0));

#ifdef BLOOM_SMOOTHING
    float bloomSmoothingFactor = 1.0 - pow(0.65, frameTime * 50.0);
#endif

#if MOTION_BLUR_EFFECT == 1 && defined MOTION_BLUR_BLOOM_FOG_FIX
    float SdotU = dot(sunVec, upVec);
    float sunFactor = SdotU < 0.0 ? clamp(SdotU + 0.375, 0.0, 0.75) * 1.33333 : clamp(SdotU + 0.03125, 0.0, 0.0625) * 16.0;
#endif

//Common Functions//
#ifdef BLOOM_SMOOTHING
    #include "/lib/misc/reprojection.glsl"
#endif

vec3 BloomTile(float lod, vec2 offset, vec2 scaledCoord, float tileWeight) {
    vec3 bloom = vec3(0.0);
    float scale = exp2(lod);
    vec2 scaledCoordMinusOffset = scaledCoord - offset;
    vec2 coord = scaledCoordMinusOffset * scale;
    // Keep a two-texel border for bilinear reads and adjacent fragment quads.
    vec2 padding = 0.5 + min(vec2(0.005), 2.0 * rescale / view) * scale;

    if (abs(coord.x - 0.5) < padding.x && abs(coord.y - 0.5) < padding.y) {
        for (int i = -3; i <= 3; i++) {
            for (int j = -3; j <= 3; j++) {
                float wg = weight[i + 3] * weight[j + 3];
                vec2 pixelOffset = vec2(i, j) / view;
                vec2 bloomCoord = (scaledCoordMinusOffset + pixelOffset) * scale;
                bloom += texture2D(colortex0, bloomCoord).rgb * wg;
            }
        }

        bloom /= 4096.0;
        bloom = pow(bloom / 128.0, vec3(0.25)) * tileWeight;

        #ifdef BLOOM_SMOOTHING
            vec3 screenPos = vec3(coord, texture2D(depthtex0, coord).x) * 2.0 - 1.0;
            vec4 viewPos = gbufferProjectionInverse * vec4(screenPos, 1.0);
            viewPos /= viewPos.w;
            vec4 worldPos = gbufferModelViewInverse * viewPos;

            vec4 previousPosition = worldPos + vec4(cameraPosition - previousCameraPosition, 0.0);
            previousPosition = gbufferPreviousModelView * previousPosition;
            previousPosition = gbufferPreviousProjection * previousPosition;
            vec2 prevCoord = previousPosition.xy / previousPosition.w * 0.5 + 0.5;

            if (max(abs(prevCoord.x - 0.5), abs(prevCoord.y - 0.5)) < 0.5) {
                float lViewPos = length(viewPos.xyz);
                float bloomSmoothingFactorM = mix(bloomSmoothingFactor, 1.0, max0(1.0 - lViewPos * 0.2));

                vec3 prevBloom = texture2D(colortex14, (prevCoord / scale + offset) / rescale).rgb;
                bloom = mix(prevBloom, bloom, bloomSmoothingFactorM);
            }
        #endif
    }

    return bloom;
}

//Includes//
#if MOTION_BLUR_EFFECT == 1
    #include "/lib/util/dither.glsl"

    #ifdef MOTION_BLUR_BLOOM_FOG_FIX
        #include "/lib/atmospherics/fog/bloomFog.glsl"
    #endif
#endif

//Program//
void main() {
    vec3 blur = vec3(0.0);

    #if BLOOM_ENABLED == 1
        vec2 scaledCoord = gl_FragCoord.xy / view * rescale;

        #if defined OVERWORLD || defined END
            blur += BloomTile(2.0, vec2(0.0      , 0.0   ), scaledCoord, 1.0);
            blur += BloomTile(3.0, vec2(0.0      , 0.26  ), scaledCoord, 1.0);
            blur += BloomTile(4.0, vec2(0.135    , 0.26  ), scaledCoord, 1.0);
            blur += BloomTile(5.0, vec2(0.2075   , 0.26  ), scaledCoord, 0.8);
            blur += BloomTile(6.0, vec2(0.135    , 0.3325), scaledCoord, 0.8);
            blur += BloomTile(7.0, vec2(0.160625 , 0.3325), scaledCoord, 0.6);
        #else
            blur += BloomTile(2.0, vec2(0.0      , 0.0   ), scaledCoord, 1.0);
            blur += BloomTile(3.0, vec2(0.0      , 0.26  ), scaledCoord, 1.0);
            blur += BloomTile(4.0, vec2(0.135    , 0.26  ), scaledCoord, 1.0);
            blur += BloomTile(5.0, vec2(0.2075   , 0.26  ), scaledCoord, 1.0);
            blur += BloomTile(6.0, vec2(0.135    , 0.3325), scaledCoord, 1.0);
            blur += BloomTile(7.0, vec2(0.160625 , 0.3325), scaledCoord, 1.0);
        #endif
    #endif

    #if MOTION_BLUR_EFFECT == 1
        vec3 color = vec3(0.0);

        float z = texture2D(depthtex1, texCoord).x;
        float dither = Bayer64(gl_FragCoord.xy);

        if (z <= 0.56) {
            color = texelFetch(colortex0, texelCoord, 0).rgb;
        } else {
            float mbwg = 0.0;
            vec2 doublePixel = 2.0 / vec2(viewWidth, viewHeight);

            vec4 currentPosition = vec4(texCoord, z, 1.0) * 2.0 - 1.0;

            vec4 viewPos = gbufferProjectionInverse * currentPosition;
            viewPos = gbufferModelViewInverse * viewPos;
            viewPos /= viewPos.w;
            float lViewPos = length(viewPos.xyz);

            #if defined DISTANT_HORIZONS || defined VOXY
                #ifdef DISTANT_HORIZONS
                    float z1lod = texelFetch(dhDepthTex1, texelCoord, 0).r;
                    vec4 screenPos1Lod = vec4(texCoord, z1lod, 1.0);
                    vec4 viewPos1Lod = dhProjectionInverse * (screenPos1Lod * 2.0 - 1.0);
                #elif defined VOXY
                    float z1lod = texelFetch(vxDepthTexOpaque, texelCoord, 0).r;
                    vec4 screenPos1Lod = vec4(texCoord, z1lod, 1.0);
                    vec4 viewPos1Lod = vxProjInv * (screenPos1Lod * 2.0 - 1.0);
                #endif
                viewPos1Lod /= viewPos1Lod.w;
                lViewPos = min(lViewPos, length(viewPos1Lod.xyz));
            #endif

            vec3 cameraOffset = cameraPosition - previousCameraPosition;

            vec4 previousPosition = viewPos + vec4(cameraOffset, 0.0);
            previousPosition = gbufferPreviousModelView * previousPosition;
            previousPosition = gbufferPreviousProjection * previousPosition;
            previousPosition /= previousPosition.w;

            vec2 velocity = (currentPosition - previousPosition).xy;
            velocity = velocity / (1.0 + length(velocity)) * MOTION_BLURRING_STRENGTH;

            #ifndef LOW_QUALITY_MOTION_BLUR
                int sampleCount = 9;
                velocity *= 0.02;
            #else
                int sampleCount = 3;
                velocity *= 0.06;
            #endif

            vec2 coord = texCoord - velocity * (float(sampleCount) / 2.0 - 1.0 + dither);
            for (int i = 0; i < sampleCount; i++, coord += velocity) {
                vec2 coordb = clamp(coord, doublePixel, 1.0 - doublePixel);
                vec3 sampleb = texture2DLod(colortex0, coordb, 0).rgb;

                #ifdef MOTION_BLUR_BLOOM_FOG_FIX
                    float z1 = texture2D(depthtex1, coordb).r;
                    vec4 screenPos = vec4(coordb, z1, 1.0);
                    vec4 viewPos = gbufferProjectionInverse * (screenPos * 2.0 - 1.0);
                    viewPos /= viewPos.w;
                    float lViewPos = length(viewPos.xyz);

                    #if defined DISTANT_HORIZONS || defined VOXY
                        #ifdef DISTANT_HORIZONS
                            float z1lod = texture2D(dhDepthTex1, coordb).r;
                            vec4 screenPos1Lod = vec4(texCoord, z1lod, 1.0);
                            vec4 viewPos1Lod = dhProjectionInverse * (screenPos1Lod * 2.0 - 1.0);
                        #elif defined VOXY
                            float z1lod = texture2D(vxDepthTexOpaque, coordb).r;
                            vec4 screenPos1Lod = vec4(texCoord, z1lod, 1.0);
                            vec4 viewPos1Lod = vxProjInv * (screenPos1Lod * 2.0 - 1.0);
                        #endif
                        viewPos1Lod /= viewPos1Lod.w;
                        lViewPos = min(lViewPos, length(viewPos1Lod.xyz));
                    #endif

                    // Remove bloom fog from mb samples or else we get edge artifacts
                    sampleb /= GetBloomFog(lViewPos);
                #endif

                color += sampleb;
                mbwg += 1.0;
            }
            color /= mbwg;

            #ifdef MOTION_BLUR_BLOOM_FOG_FIX
                // Reapply bloom fog because we removed it from our samples
                color *= GetBloomFog(lViewPos);
            #endif
        }
    #endif

    #ifndef BLOOM_SMOOTHING
        /* DRAWBUFFERS:3 */
        gl_FragData[0] = vec4(blur, 1.0);

        #if MOTION_BLUR_EFFECT == 1
        /* DRAWBUFFERS:30 */
            gl_FragData[1] = vec4(color, 1.0);
        #endif
    #else
        /* RENDERTARGETS: 14 */
        gl_FragData[0] = vec4(blur, 1.0);

        #if MOTION_BLUR_EFFECT == 1
            /* RENDERTARGETS: 14,0 */
            gl_FragData[1] = vec4(color, 1.0);
        #endif
    #endif
}

#endif

//////////Vertex Shader//////////Vertex Shader//////////Vertex Shader//////////
#ifdef VERTEX_SHADER

noperspective out vec2 texCoord;

#if MOTION_BLUR_EFFECT == 1 && defined MOTION_BLUR_BLOOM_FOG_FIX
    flat out vec3 upVec, sunVec;
#endif

//Attributes//

//Common Variables//

//Common Functions//

//Includes//

//Program//
void main() {
    gl_Position = ftransform();

    texCoord = gl_MultiTexCoord0.xy;

    #if MOTION_BLUR_EFFECT == 1 && defined MOTION_BLUR_BLOOM_FOG_FIX
        upVec = normalize(gbufferModelView[1].xyz);
        sunVec = GetSunVector();
    #endif
}

#endif
