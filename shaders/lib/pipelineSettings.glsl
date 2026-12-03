/*
const int colortex0Format = R11F_G11F_B10F; //main color
const int colortex1Format = RGB8_SNORM;     //half res normalM
const int colortex2Format = RGB10_A2;       //taa
const int colortex3Format = RGBA8;          //(cloud/water map on deferred/gbuffer) | translucentMult & bloom & final color
const int colortex4Format = RGBA8_SNORM;    //normalM & reflection strength
const int colortex5Format = RGBA8;          //scene image for water reflections & volumetric cloud linear depth & volumetric light factor
const int colortex6Format = RGB8;           //smoothnessD & materialMask & skyLightFactor
const int colortex7Format = RGBA16F;        //(cloud/water map on gbuffer) | reflection temporal image (rgb) & previous depth
const int colortex8Format = RGBA16F;        //SSR results for WSR, topmost translucent opacity

const int colortex12Format = RGBA8;         //Improved Rain
const int colortex13Format = R8;            //Entity linear depth for vl blending
const int colortex14Format = RGB16;         //Bloom Smoothing

const int colortex18Format = R8;            //shadow for voxy chunks
const int colortex19Format = RGBA8;         //scene image for voxy reflections
*/

const bool colortex0Clear = true;
const bool colortex1Clear = false;
const bool colortex2Clear = false;
const bool colortex3Clear = true;
const bool colortex4Clear = false;
#if LIGHTSHAFT_QUALI_DEFINE == 0 && !defined END
    const bool colortex5Clear = true;
#else
    const bool colortex5Clear = false;
#endif
const bool colortex6Clear = true;
const bool colortex7Clear = false;

const bool colortex12Clear = true;
const bool colortex13Clear = true;
const bool colortex14Clear = false;

const bool colortex18Clear = false;
const bool colortex19Clear = false;
//

const int noiseTextureResolution = 128;

const bool shadowHardwareFiltering = true;
const float shadowDistanceRenderMul = 1.0;

#ifndef END
    const float entityShadowDistanceMul = 0.125;
#else
    const float entityShadowDistanceMul = 1.0;
#endif

const float drynessHalflife = 300.0;
const float wetnessHalflife = 300.0;

const float ambientOcclusionLevel = 1.0;
