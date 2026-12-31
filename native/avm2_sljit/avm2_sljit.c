#define _DEFAULT_SOURCE 1
#define SLJIT_CONFIG_AUTO 1
#define SLJIT_WX_EXECUTABLE_ALLOCATOR 1
#define SLJIT_VERBOSE 0
#define SLJIT_DEBUG 0

#include "sljit_src/sljitLir.c"

#define HL_NAME(n) avm2_sljit_##n
#include <hl.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* =========================================================================
 * RegOp Opcodes (must match SwfAbcToHlJit.hx RegOp 1:1)
 * ========================================================================= */
enum {
	ROP_NOP = 0,
	ROP_CONST_I = 1,
	ROP_CONST_F = 2,
	ROP_MOV_I = 3,
	ROP_MOV_F = 4,
	ROP_I2F = 5,
	ROP_U2F = 6,
	ROP_F2I = 7,

	ROP_ADD_I = 8,
	ROP_SUB_I = 9,
	ROP_MUL_I = 10,
	ROP_NEG_I = 11,
	ROP_INCR_I = 12,
	ROP_DECR_I = 13,
	ROP_SHL_I = 14,
	ROP_SHR_I = 15,
	ROP_USHR_I = 16,
	ROP_AND_I = 17,
	ROP_OR_I = 18,
	ROP_XOR_I = 19,
	ROP_BITNOT_I = 20,
	ROP_NOT_B = 21,

	ROP_ADD_F = 22,
	ROP_SUB_F = 23,
	ROP_MUL_F = 24,
	ROP_DIV_F = 25,
	ROP_MOD_F = 26,
	ROP_NEG_F = 27,

	ROP_CMP_I = 28,
	ROP_CMP_F = 29,

	ROP_GET_SLOT_I = 30,
	ROP_GET_SLOT_F = 31,
	ROP_SET_SLOT_I = 32,
	ROP_SET_SLOT_F = 33,

	ROP_LABEL = 34,
	ROP_JMP = 35,
	ROP_JCC_I = 36,
	ROP_JCC_F = 37,
	ROP_JNZ_I = 38,
	ROP_JZ_I = 39,
	ROP_CALL_SELF = 40,
	ROP_RET_VOID = 41,
	ROP_RET_I = 42,
	ROP_RET_F = 43,
	ROP_GAS_CHARGE = 44,

	ROP_SIGN1_I = 45,
	ROP_SIGN8_I = 46,
	ROP_SIGN16_I = 47,

	ROP_MOPS_LI8 = 48,
	ROP_MOPS_LI16 = 49,
	ROP_MOPS_LI32 = 50,
	ROP_MOPS_LF32 = 51,
	ROP_MOPS_LF64 = 52,
	ROP_MOPS_SI8 = 53,
	ROP_MOPS_SI16 = 54,
	ROP_MOPS_SI32 = 55,
	ROP_MOPS_SF32 = 56,
	ROP_MOPS_SF64 = 57,

	ROP_VEC_LEN = 58,
	ROP_VEC_GET_I = 59,
	ROP_VEC_GET_F = 60,
	ROP_VEC_SET_I = 61,
	ROP_VEC_SET_F = 62,

	ROP_MATH_ABS_F = 63,
	ROP_MATH_MIN_F = 64,
	ROP_MATH_MAX_F = 65,
	ROP_MATH_UNARY_F = 66,
	ROP_MATH_BINARY_F = 67,
	ROP_HOST_OP_F = 68,

	/* Dynamic dense int32 Array fast ops (OOB read -> 0, OOB write -> hostCall grow) */
	ROP_ARR_GET_I = 69,
	ROP_ARR_SET_I = 70,

	/* 64-bit Object-Pointer Register & Cross-Object / Polymorphic Dispatch Ops */
	ROP_CONST_NULL = 71,
	ROP_MOV_P = 72,
	ROP_THIS_P = 73,
	ROP_GET_SLOT_O = 74,
	ROP_SET_SLOT_O = 75,
	ROP_GET_OBJ_SLOT_I = 76,
	ROP_GET_OBJ_SLOT_F = 77,
	ROP_GET_OBJ_SLOT_O = 78,
	ROP_SET_OBJ_SLOT_I = 79,
	ROP_SET_OBJ_SLOT_F = 80,
	ROP_SET_OBJ_SLOT_O = 81,
	ROP_CMP_P = 82,
	ROP_JCC_P = 83,
	ROP_CALL_OBJ = 84,
	ROP_RET_O = 85,
	ROP_CALL_CLOSURE = 86,
	ROP_FRAME_COPY = 87,
	ROP_FRAME_CONST = 88,
	ROP_FRAME_GET = 89,
	ROP_FRAME_STRING = 90,

	/* HL-Style Whole-Method Unified Dynamic & Property / Dispatch RegOps */
	ROP_CONST_VAL = 91,
	ROP_CONST_OBJ = 92,
	ROP_MOV_V = 93,
	ROP_BOX_I = 94,
	ROP_BOX_F = 95,
	ROP_BOX_O = 96,
	ROP_UNBOX_I = 97,
	ROP_UNBOX_U = 98,
	ROP_UNBOX_F = 99,
	ROP_UNBOX_B = 100,
	ROP_UNBOX_O = 101,
	ROP_COERCE_S = 102,
	ROP_CONVERT_S = 103,
	ROP_COERCE_O = 104,
	ROP_GET_SLOT_V = 105,
	ROP_SET_SLOT_V = 106,
	ROP_PROP_GET_V = 107,
	ROP_PROP_GET_F = 108,
	ROP_PROP_GET_I = 109,
	ROP_PROP_SET_V = 110,
	ROP_PROP_SET_F = 111,
	ROP_PROP_SET_I = 112,
	ROP_LATE_GET_V = 113,
	ROP_LATE_SET_V = 114,
	ROP_LEX_GET_V = 115,
	ROP_NEW_REC = 116,
	ROP_NEW_ARR = 117,
	ROP_DYN_ADD = 118,
	ROP_DYN_EQ = 119,
	ROP_DYN_CMP = 120,
	ROP_STR_EQ = 121,
	ROP_TYPEOF_S = 122,
	ROP_IS_TYPE = 123,
	ROP_AS_TYPE = 124,
	ROP_COERCE_TYPE = 125,
	ROP_CALL_DYN = 126,
	ROP_RET_V = 127,
	ROP_MOD_I = 128,
	ROP_LATE_GET_IF = 129,
	ROP_LATE_GET_II = 130,
	ROP_LATE_SET_IF = 131,
	ROP_LATE_SET_II = 132,
	ROP_CHECK_NONNULL_P = 133
};

enum {
	CC_EQ = 0,
	CC_NEQ = 1,
	CC_LT = 2,
	CC_LTE = 3,
	CC_GT = 4,
	CC_GTE = 5,
	CC_NOTLT = 6,
	CC_NOTLTE = 7,
	CC_NOTGT = 8,
	CC_NOTGTE = 9
};

/* Match NAT_* math function codes in SwfAbcToHlJit.hx */
enum {
	NAT_SQRT = 1,
	NAT_SIN = 2,
	NAT_COS = 3,
	NAT_TAN = 4,
	NAT_ATAN2 = 5,
	NAT_POW = 6,
	NAT_FFLOOR = 7,
	NAT_FCEIL = 8,
	NAT_EXP = 9,
	NAT_LOG = 10
};

#define REG_POOL_CAP 8192

typedef struct Avm2SljitBundle Avm2SljitBundle;

typedef struct Avm2ObjJitHdr {
	int32_t  vtableId;
	int32_t  dirtyFlag;
	int32_t *slotTags;
	double  *slotNums;
	void   **slotObjs;
	int32_t  slotLen;
	int32_t  wholeVtableId;
	int32_t  objFlags;
	int32_t  shapeId;
	int32_t  dynLen;
	int32_t  _padDyn;
	int32_t *dynTags;
	double  *dynNums;
	void   **dynObjs;
} Avm2ObjJitHdr;

typedef struct CallObjSiteIc {
	int32_t vt0;
	int32_t mid0;
	int32_t vt1;
	int32_t mid1;
	int32_t vt2;
	int32_t mid2;
	int32_t vt3;
	int32_t mid3;
} CallObjSiteIc;

typedef struct WholePropWay {
	int32_t  guardKey;
	int16_t  kind;
	int16_t  slotType;
	int16_t  expectedVt;
	int16_t  flags;        /* bit0=clipChildCheck, bit1=allowWithHost */
	int32_t  slotOrCode;
	void    *keyGuard;
	int32_t  recTagOff;
	int32_t  recNumOff;
	int32_t  recObjOff;
	int16_t  inlineKeyLen;
	uint16_t inlineKeyChars[16];
} WholePropWay;

typedef struct WholeCallWay {
	int32_t guardKey;
	int32_t targetMethodId;
	int32_t isWhole;
	int32_t expectedVmId;
	int32_t expectedGlobalGen;
	int32_t _padCall;
	Avm2SljitBundle *bundle;
} WholeCallWay;

typedef struct WholeSiteMeta {
	int32_t      siteKind;
	int32_t      pc;
	int32_t      refund;
	int32_t      namePoolIdx;
	int32_t      clipReadCode;
	int32_t      clipWriteCode;
	int32_t      flags;
	int32_t      _padSite;
	void        *nameStrObj;
	WholePropWay *lateWays;
	WholePropWay propWays[2];
	WholeCallWay callWays[4];
} WholeSiteMeta;

typedef struct WholeShadowFrame {
	void   *receiver;
	int32_t unitIndex;
	int32_t methodIndex;
	int32_t curPc;
	int32_t _padFrame;
} WholeShadowFrame;

#define MAX_VTABLES 16384
static Avm2SljitBundle *g_vtable_bundles[MAX_VTABLES];
static Avm2SljitBundle *g_whole_vtable_bundles[MAX_VTABLES];
static Avm2SljitBundle *g_active_bundles_head = NULL;
static int32_t g_live_sljit_code_bytes = 0;
static void *g_swf_obj_hl_type = NULL;
static int   g_obj_jithdr_off  = 0;

static inline Avm2ObjJitHdr* get_obj_jithdr(void *objPtr) {
	if (objPtr == NULL || g_obj_jithdr_off <= 0) return NULL;
	if (*(void**)objPtr != g_swf_obj_hl_type) return NULL;
	return *(Avm2ObjJitHdr**)((uint8_t*)objPtr + g_obj_jithdr_off);
}

typedef struct Avm2ClosureFastHdr {
	Avm2SljitBundle *bundle;
	Avm2ObjJitHdr   *actHdr;
	void            *outerObj;
	Avm2ObjJitHdr   *outerHdr;
	int32_t          actNumMask;
	int32_t          outerNumMask;
	int32_t          valid;
	int32_t          fastMode;
	int32_t          dirtyFlags;
	int32_t          _pad;
} Avm2ClosureFastHdr;

static void *g_swf_fn_hl_type = NULL;
static int   g_fn_fasthdr_off = 0;

static inline Avm2ClosureFastHdr* get_fn_fasthdr(void *fnPtr) {
	if (fnPtr == NULL || g_fn_fasthdr_off <= 0) return NULL;
	if (*(void**)fnPtr != g_swf_fn_hl_type) return NULL;
	vbyte *b = *(vbyte**)((uint8_t*)fnPtr + g_fn_fasthdr_off);
	return (Avm2ClosureFastHdr*)b;
}

typedef struct Avm2SljitCtx {
	int32_t *ri;           /* current frame int32 register base */
	double  *rf;           /* current frame float64 register base */
	void   **rp;           /* current frame object-pointer register base */
	int32_t *slotTags;     /* &receiver.slotTags[0] */
	double  *slotNums;     /* &receiver.slotNums[0] */
	void   **slotObjs;     /* &receiver.slotObjs[0] */
	void    *thisObj;      /* current receiver SwfAvm2Object* */
	void    *retObj;       /* returned object pointer for JObj (12) */
	int32_t  wroteObjSlot; /* set to 1 if any object slot was written */
	int32_t  _padCtx;
	uint8_t *vmState;      /* jitVmState: 0=gas, 4=depth, 8=trap, 12=domLen, 16=retF64, 24=v0Len, 28=v1Len, 32=wroteObj, 36=retI32 */
	uint8_t *domData;      /* domainMemory raw bytes */
	uint8_t *vec0Ptr;      /* vec0 raw int32_t* or double* */
	uint8_t *vec1Ptr;      /* vec1 raw int32_t* or double* */
	vclosure *hostClosure; /* Haxe (Int, Int, Float, Float) -> Float */
	Avm2SljitBundle *bundle;
	int32_t *rvTag;
	double  *rvNum;
	void   **rvObj;
	void   **objPoolBase;
	void   **valObjBase;
	void   **slowIoObjs;
	uint8_t *shadowMetaPtr;
	vclosure *wholeSlowFn;
	int32_t  wholeFieldHits;
	int32_t  wholeCallHits;
	int32_t  activeWholeMethodId;
	int32_t  cDepth;
	int32_t  _padWhole;
	WholeShadowFrame cFrames[68];
	int32_t  poolI[REG_POOL_CAP];
	double   poolF[REG_POOL_CAP];
	void    *poolP[REG_POOL_CAP];
	int32_t  poolVTag[REG_POOL_CAP];
	double   poolVNum[REG_POOL_CAP];
} Avm2SljitCtx;

typedef sljit_sw (SLJIT_FUNC *SljitMethodFn)(Avm2SljitCtx *ctx);

typedef struct Avm2SljitMethodMeta {
	int32_t numIntRegs;
	int32_t numFloatRegs;
	int32_t numPtrRegs;
	int32_t numLocalIntRegs;
	int32_t numLocalFloatRegs;
	int32_t numLocalPtrRegs;
	int32_t methodNameId;
	int32_t writesAnySlot;
	int32_t paramCount;
	int32_t retKind;       /* 1=void, 2=int, 3=float, 4=bool, 12=obj, 13=dyn */
	int32_t retTag;
	int32_t paramKinds[32];
	int32_t paramExpectedVt[32];
	int32_t paramOkGuard0[32];
	int32_t paramOkGuard1[32];
	int32_t isWholeMethod;
	int32_t numValRegs;
	int32_t numLocalValRegs;
	int32_t unitIndex;
	int32_t abcMethodIndex;
	int32_t minArgs;
	int32_t receiverIsClip;
	int32_t objConstBase;
	int32_t numObjConsts;
	int32_t paramTypeCodes[32];
	int32_t optDefTags[32];
	int32_t optDefObjIdx[32];
	double  optDefNums[32];
	int32_t numWholeSites;
	WholeSiteMeta *wholeSites;
	int32_t numCallSites;
	int32_t *callSiteOffsets;
	int32_t *callSiteCounts;
	int32_t *callArgsFlat;
	CallObjSiteIc *callSiteObjIc;
	double *ownedFloats;
	SljitMethodFn fn;
	sljit_uw codeSize;
} Avm2SljitMethodMeta;

struct Avm2SljitBundle {
	int32_t methodCount;
	int32_t isAlive;
	int32_t wholeBundleUid;
	int32_t _padBundle;
	varray *pinnedObjs;
	Avm2SljitMethodMeta *methods;
	Avm2SljitBundle *prevBundle;
	Avm2SljitBundle *nextBundle;
};

/* =========================================================================
 * Runtime C Helpers Invoked Directly From SLJIT Machine Code (x86_64 & ARM64)
 * ========================================================================= */

/* Exact ECMA-262 / AS3 ToInt32(double): bit-identical across x86_64 & ARM64 */
static sljit_s32 SLJIT_FUNC helper_as3_f2i(double d) {
	if (!isfinite(d) || d == 0.0) return 0;
	if (d >= -2147483648.0 && d <= 2147483647.0) return (int32_t)d;
	double m = fmod(trunc(d), 4294967296.0);
	if (m < 0.0) m += 4294967296.0;
	if (m >= 2147483648.0) m -= 4294967296.0;
	return (int32_t)m;
}

static double SLJIT_FUNC helper_math_unary(sljit_sw code, double x) {
	switch (code) {
		case NAT_SQRT:   return sqrt(x);
		case NAT_SIN:    return sin(x);
		case NAT_COS:    return cos(x);
		case NAT_TAN:    return tan(x);
		case NAT_FFLOOR: return floor(x);
		case NAT_FCEIL:  return ceil(x);
		case NAT_EXP:    return exp(x);
		case NAT_LOG:    return log(x);
		default:         return 0.0;
	}
}

static double SLJIT_FUNC helper_math_binary(sljit_sw code, double x, double y) {
	if (code == NAT_ATAN2) return atan2(x, y);
	return pow(x, y);
}

static double SLJIT_FUNC helper_fmod(double x, double y) {
	int32_t iy = (int32_t)y;
	if (iy != 0 && (double)iy == y) {
		int32_t ix = (int32_t)x;
		if ((double)ix == x && !(ix == (-2147483647 - 1) && iy == -1)) {
			if (ix == 0) return x;
			int32_t rem = ix % iy;
			if (rem == 0 && ix < 0) return -0.0;
			return (double)rem;
		}
	}
	return fmod(x, y);
}

#include "avm2_whole.h"


/* Baseline uses domData for the live arena header, vec0 for the read cache
 * and vmState[24] for the register base. These methods never emit vector or
 * domain-memory operations. Object header offsets match SwfAvm2Object. */
static sljit_sw SLJIT_FUNC helper_frame_get(Avm2SljitCtx *ctx, sljit_sw offset, sljit_sw site) {
	Avm2ObjJitHdr *arena = (Avm2ObjJitHdr*)ctx->domData;
	/* Two (class UID, shape ID, slot ID) triples per GET_PROP. */
	const int32_t *cache = (const int32_t*)(ctx->vec0Ptr + 40) + 6 * site;
	int i = *(int32_t*)(ctx->vmState + 24) + (int)offset;
	if (!cache[0] || (unsigned)i >= (unsigned)arena->slotLen || arena->slotTags[i] != 6) return 0;
	Avm2ObjJitHdr *obj = get_obj_jithdr(arena->slotObjs[i]);
	if (!obj || *(int32_t*)((uint8_t*)obj + 44) != arena->vtableId) return 0;
	int uid = *(int32_t*)((uint8_t*)obj + 40);
	if (!uid) return 0;
	Avm2ObjJitHdr *dyn = (Avm2ObjJitHdr*)((uint8_t*)obj + 48);
	if (uid != cache[0] || (cache[1] && cache[1] != dyn->vtableId)) {
		cache += 3;
		if (uid != cache[0] || (cache[1] && cache[1] != dyn->vtableId)) return 0;
	}
	if (cache[1]) obj = dyn;
	int id = cache[2];
	if ((unsigned)id >= (unsigned)obj->slotLen) return 0;
	int tag = obj->slotTags[id];
	if (tag < 3 || tag > 6 || (tag == 6 && (!obj->slotObjs || !obj->slotObjs[id]))) return 0;
	arena->slotTags[i] = tag;
	arena->slotNums[i] = obj->slotNums[id];
	arena->slotObjs[i] = tag == 6 ? obj->slotObjs[id] : NULL;
	++*(int32_t*)(ctx->vmState + 28);
	return 1;
}

static double SLJIT_FUNC helper_host_op(Avm2SljitCtx *ctx, sljit_sw packedA, double a0, double a1) {
	vclosure *cl = ctx->hostClosure;
	if (cl == NULL) return 0.0;
	int hop = (int)(packedA & 0xFF);
	int descId = (int)((uint32_t)packedA >> 8);
	if (cl->hasValue) {
		return ((double(*)(vdynamic*, int, int, double, double))cl->fun)(cl->value, hop, descId, a0, a1);
	} else {
		return ((double(*)(int, int, double, double))cl->fun)(hop, descId, a0, a1);
	}
}

/* Helper for intra-bundle CALL_SELF (handles register window shift & depth check) */
static sljit_sw SLJIT_FUNC helper_call_self(Avm2SljitCtx *ctx, sljit_sw packedIds, sljit_sw dstReg) {
	int callerId = (int)((packedIds >> 32) & 0xFFFF);
	int calleeId = (int)((packedIds >> 16) & 0xFFFF);
	int siteIdx  = (int)(packedIds & 0xFFFF);

	Avm2SljitBundle *b = ctx->bundle;
	Avm2SljitMethodMeta *caller = &b->methods[callerId];
	Avm2SljitMethodMeta *callee = &b->methods[calleeId];

	int32_t *depthPtr = (int32_t*)(ctx->vmState + 4);
	int32_t *trapPtr  = (int32_t*)(ctx->vmState + 8);
	int32_t nextDepth = (*depthPtr) + 1;
	if (nextDepth > 64) {
		*trapPtr = 2;
		return 2;
	}

	int32_t *nextRi = ctx->ri + caller->numIntRegs;
	double  *nextRf = ctx->rf + caller->numFloatRegs;
	void   **nextRp = ctx->rp + caller->numPtrRegs;
	if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP ||
	    (nextRf - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP ||
	    (nextRp - ctx->poolP) + callee->numPtrRegs >= REG_POOL_CAP) {
		*trapPtr = 2;
		return 2;
	}

	int argOff = caller->callSiteOffsets[siteIdx];
	int argCnt = caller->callSiteCounts[siteIdx];
	int pI = 0, pF = 0, pP = 0;
	for (int i = 0; i < argCnt; i++) {
		int srcReg = caller->callArgsFlat[argOff + i];
		int pk = callee->paramKinds[i];
		if (pk == 3) { /* JFloat */
			nextRf[pF++] = ctx->rf[srcReg];
		} else if (pk == 12) { /* JObj */
			nextRp[pP++] = ctx->rp[srcReg];
		} else if (pk == 2 || pk == 4) {
			nextRi[pI++] = ctx->ri[srcReg];
		}
	}
	for (int z = pI; z < callee->numLocalIntRegs; z++) nextRi[z] = 0;
	for (int z = pF; z < callee->numLocalFloatRegs; z++) nextRf[z] = 0.0;
	for (int z = pP; z < callee->numPtrRegs; z++) nextRp[z] = NULL;

	int32_t *savedRi = ctx->ri;
	double  *savedRf = ctx->rf;
	void   **savedRp = ctx->rp;
	ctx->ri = nextRi;
	ctx->rf = nextRf;
	if (callee->numPtrRegs > 0) ctx->rp = nextRp;
	*depthPtr = nextDepth;

	sljit_sw subTrap = callee->fn(ctx);

	*depthPtr = nextDepth - 1;
	ctx->ri = savedRi;
	ctx->rf = savedRf;
	if (callee->numPtrRegs > 0) ctx->rp = savedRp;

	if (subTrap != 0 || *trapPtr != 0) {
		if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
		return *trapPtr;
	}

	if (dstReg >= 0) {
		if (callee->retKind == 3) {
			savedRf[dstReg] = *(double*)(ctx->vmState + 16);
		} else if (callee->retKind == 12) {
			savedRp[dstReg] = ctx->retObj;
		} else if (callee->retKind != 1) {
			savedRi[dstReg] = *(int32_t*)(ctx->vmState + 36);
		}
	}
	return 0;
}

#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
static inline int avm2_ctz32_fast(uint32_t x) { unsigned long idx = 0; _BitScanForward(&idx, x); return (int)idx; }
#else
static inline int avm2_ctz32_fast(uint32_t x) { return __builtin_ctz(x); }
#endif

/* Direct C-level SLJIT-to-SLJIT lexical closure call (ROP_CALL_CLOSURE) — zero Haxe transitions! */
static sljit_sw SLJIT_FUNC helper_call_closure(Avm2SljitCtx *ctx, void *fnObj, sljit_sw packedIds, sljit_sw dstReg) {
	int callerId = (int)((packedIds >> 32) & 0xFFFF);
	int dstKind  = (int)((packedIds >> 16) & 0xFFFF);
	int siteIdx  = (int)(packedIds & 0xFFFF);

	int32_t *depthPtr = (int32_t*)(ctx->vmState + 4);
	int32_t *trapPtr  = (int32_t*)(ctx->vmState + 8);
	if (fnObj == NULL) {
		*trapPtr = 7;
		return 7;
	}
	Avm2ClosureFastHdr *cHdr = get_fn_fasthdr(fnObj);
	if (cHdr == NULL || !cHdr->valid || cHdr->bundle == NULL || !cHdr->bundle->isAlive) {
		*trapPtr = 7;
		return 7;
	}

	Avm2SljitBundle *callerBundle = ctx->bundle;
	Avm2SljitMethodMeta *caller = &callerBundle->methods[callerId];
	Avm2SljitMethodMeta *callee = &cHdr->bundle->methods[0];
	int argOff = caller->callSiteOffsets[siteIdx];
	int argCnt = caller->callSiteCounts[siteIdx];

	int32_t nextDepth = (*depthPtr) + 1;
	if (nextDepth > 64) {
		*trapPtr = 2;
		return 2;
	}

	int32_t *savedRi = ctx->ri;
	int32_t *nextRi  = savedRi + caller->numIntRegs;

	/* Ultra-fast specialized path: int/bool param lexical closure sharing caller's live Activation */
	if (cHdr->fastMode == 1 && cHdr->actHdr != NULL && ctx->slotTags == cHdr->actHdr->slotTags && argCnt == callee->paramCount) {
		if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP) {
			*trapPtr = 2;
			return 2;
		}
		double *savedRfFast = ctx->rf;
		if (callee->numFloatRegs > 0) {
			double *nextRfFast = savedRfFast + caller->numFloatRegs;
			if ((nextRfFast - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP) {
				*trapPtr = 2;
				return 2;
			}
			ctx->rf = nextRfFast;
		}
		const int32_t *flat = caller->callArgsFlat + argOff;
		for (int i = 0; i < argCnt; i++) {
			nextRi[i] = savedRi[flat[i] & 0xFFFF];
		}
		ctx->ri = nextRi;
		ctx->bundle = cHdr->bundle;
		*depthPtr = nextDepth;

		sljit_sw subTrap = callee->fn(ctx);

		*depthPtr = nextDepth - 1;
		ctx->ri = savedRi;
		ctx->rf = savedRfFast;
		ctx->bundle = callerBundle;
		if (callee->writesAnySlot) cHdr->dirtyFlags |= 1;
		if (subTrap != 0 || *trapPtr != 0) {
			if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
			return *trapPtr;
		}
		if (dstReg >= 0) {
			if (dstKind == 2 && (callee->retKind == 2 || callee->retKind == 4)) {
				savedRi[dstReg] = *(int32_t*)(ctx->vmState + 36);
			} else {
				double rv = (callee->retKind == 1) ? 0.0 : *(double*)(ctx->vmState + 16);
				if (dstKind == 2) savedRi[dstReg] = helper_as3_f2i(rv);
				else if (dstKind == 3) savedRfFast[dstReg] = rv;
			}
		}
		return 0;
	}

	int hasOuter = (cHdr->outerObj != NULL) ? 1 : 0;
	int userParams = callee->paramCount - hasOuter;
	if (argCnt != userParams) {
		*trapPtr = 7;
		return 7;
	}

	Avm2ObjJitHdr *actHdr = cHdr->actHdr;
	if (cHdr->actNumMask != 0 || callee->writesAnySlot) {
		if (actHdr == NULL || actHdr->slotTags == NULL || actHdr->slotNums == NULL) {
			*trapPtr = 7;
			return 7;
		}
		if (ctx->slotTags != actHdr->slotTags) {
			uint32_t mask = (uint32_t)cHdr->actNumMask;
			while (mask != 0) {
				int sl = avm2_ctz32_fast(mask);
				if (sl >= actHdr->slotLen) { *trapPtr = 7; return 7; }
				int tg = actHdr->slotTags[sl];
				if (tg != 4 && tg != 5) { *trapPtr = 7; return 7; }
				mask &= (mask - 1);
			}
		}
	}

	Avm2ObjJitHdr *oHdr = cHdr->outerHdr;
	if (hasOuter) {
		if (oHdr == NULL || oHdr->vtableId <= 0 || oHdr->vtableId != callee->paramExpectedVt[userParams]) {
			*trapPtr = 7;
			return 7;
		}
		uint32_t omask = (uint32_t)cHdr->outerNumMask;
		while (omask != 0) {
			int sl = avm2_ctz32_fast(omask);
			if (sl >= oHdr->slotLen) { *trapPtr = 7; return 7; }
			int tg = oHdr->slotTags[sl];
			if (tg != 4 && tg != 5) { *trapPtr = 7; return 7; }
			omask &= (omask - 1);
		}
	}

	double  *savedRf = ctx->rf;
	void   **savedRp = ctx->rp;
	double  *nextRf  = savedRf + caller->numFloatRegs;
	void   **nextRp  = savedRp + caller->numPtrRegs;
	if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP ||
	    (nextRf - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP ||
	    (nextRp - ctx->poolP) + callee->numPtrRegs >= REG_POOL_CAP) {
		*trapPtr = 2;
		return 2;
	}

	int pI = 0, pF = 0, pP = 0;
	for (int i = 0; i < argCnt; i++) {
		int enc = caller->callArgsFlat[argOff + i];
		int srcReg = enc & 0xFFFF;
		int srcKind = (enc >> 16) & 0xFF;
		int pk = callee->paramKinds[i];
		if (pk == 2) {
			if (srcKind == 2) nextRi[pI++] = savedRi[srcReg];
			else {
				double d = savedRf[srcReg];
				int32_t iv = (int32_t)d;
				if ((double)iv == d) nextRi[pI++] = iv;
				else { *trapPtr = 7; return 7; }
			}
		} else if (pk == 3) {
			nextRf[pF++] = (srcKind == 3) ? savedRf[srcReg] : (double)savedRi[srcReg];
		} else if (pk == 4) {
			if (srcKind == 2) nextRi[pI++] = (savedRi[srcReg] != 0) ? 1 : 0;
			else { *trapPtr = 7; return 7; }
		} else {
			*trapPtr = 7;
			return 7;
		}
	}
	if (hasOuter) {
		nextRp[pP++] = cHdr->outerObj;
		oHdr->dirtyFlag = 0;
	}
	for (int z = pI; z < callee->numIntRegs; z++) nextRi[z] = 0;
	for (int z = pF; z < callee->numFloatRegs; z++) nextRf[z] = 0.0;
	for (int z = pP; z < callee->numPtrRegs; z++) nextRp[z] = NULL;

	int32_t *savedTags = ctx->slotTags;
	double  *savedNums = ctx->slotNums;
	void   **savedObjs = ctx->slotObjs;
	void    *savedThis = ctx->thisObj;

	ctx->ri = nextRi;
	ctx->rf = nextRf;
	ctx->rp = nextRp;
	ctx->bundle = cHdr->bundle;
	ctx->thisObj = NULL;
	ctx->slotTags = actHdr ? actHdr->slotTags : NULL;
	ctx->slotNums = actHdr ? actHdr->slotNums : NULL;
	ctx->slotObjs = actHdr ? actHdr->slotObjs : NULL;
	*depthPtr = nextDepth;

	sljit_sw subTrap = callee->fn(ctx);

	*depthPtr = nextDepth - 1;
	ctx->ri = savedRi;
	ctx->rf = savedRf;
	ctx->rp = savedRp;
	ctx->bundle = callerBundle;
	ctx->thisObj = savedThis;
	ctx->slotTags = savedTags;
	ctx->slotNums = savedNums;
	ctx->slotObjs = savedObjs;

	if (callee->writesAnySlot) cHdr->dirtyFlags |= 1;
	if (hasOuter && oHdr->dirtyFlag) cHdr->dirtyFlags |= 2;

	if (subTrap != 0 || *trapPtr != 0) {
		if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
		return *trapPtr;
	}
	if (dstReg >= 0) {
		double rv = (callee->retKind == 1) ? 0.0 : *(double*)(ctx->vmState + 16);
		if (dstKind == 2) savedRi[dstReg] = (callee->retKind == 2 || callee->retKind == 4) ? (int32_t)rv : helper_as3_f2i(rv);
		else if (dstKind == 3) savedRf[dstReg] = rv;
	}
	return 0;
}

/* Helper for cross-object & polymorphic interface SLJIT-to-SLJIT direct dispatch (ROP_CALL_OBJ) */
static sljit_sw SLJIT_FUNC helper_call_obj(Avm2SljitCtx *ctx, void *targetObj, sljit_sw packedIds, sljit_sw dstReg) {
	int callerId     = (int)((packedIds >> 32) & 0xFFFF);
	int targetNameId = (int)((packedIds >> 16) & 0xFFFF);
	int siteIdx      = (int)(packedIds & 0xFFFF);

	int32_t *depthPtr = (int32_t*)(ctx->vmState + 4);
	int32_t *trapPtr  = (int32_t*)(ctx->vmState + 8);
	if (targetObj == NULL) {
		*trapPtr = 4; /* TypeError #1009 */
		return 4;
	}
	Avm2ObjJitHdr *tHdr = get_obj_jithdr(targetObj);
	if (tHdr == NULL || tHdr->vtableId <= 0 || tHdr->vtableId >= MAX_VTABLES) {
		*trapPtr = 7;
		return 7;
	}
	Avm2SljitBundle *tBundle = g_vtable_bundles[tHdr->vtableId];
	if (tBundle == NULL) {
		*trapPtr = 7;
		return 7;
	}

	Avm2SljitBundle *callerBundle = ctx->bundle;
	Avm2SljitMethodMeta *caller = &callerBundle->methods[callerId];
	CallObjSiteIc *ic = &caller->callSiteObjIc[siteIdx];
	int calleeId = -1;
	int vt = tHdr->vtableId;
	if (ic->vt0 == vt) {
		calleeId = ic->mid0;
	} else if (ic->vt1 == vt) {
		calleeId = ic->mid1;
	} else if (ic->vt2 == vt) {
		calleeId = ic->mid2;
	} else if (ic->vt3 == vt) {
		calleeId = ic->mid3;
	} else {
		for (int m = 0; m < tBundle->methodCount; m++) {
			if (tBundle->methods[m].methodNameId == targetNameId) {
				calleeId = m;
				break;
			}
		}
		if (calleeId >= 0) {
			ic->vt3  = ic->vt2;
			ic->mid3 = ic->mid2;
			ic->vt2  = ic->vt1;
			ic->mid2 = ic->mid1;
			ic->vt1  = ic->vt0;
			ic->mid1 = ic->mid0;
			ic->vt0  = vt;
			ic->mid0 = calleeId;
		}
	}
	if (calleeId < 0) {
		*trapPtr = 7;
		return 7;
	}

	Avm2SljitMethodMeta *callee = &tBundle->methods[calleeId];
	int32_t nextDepth = (*depthPtr) + 1;
	if (nextDepth > 64) {
		*trapPtr = 2;
		return 2;
	}

	int32_t *nextRi = ctx->ri + caller->numIntRegs;
	double  *nextRf = ctx->rf + caller->numFloatRegs;
	void   **nextRp = ctx->rp + caller->numPtrRegs;
	if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP ||
	    (nextRf - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP ||
	    (nextRp - ctx->poolP) + callee->numPtrRegs >= REG_POOL_CAP) {
		*trapPtr = 2;
		return 2;
	}

	int argOff = caller->callSiteOffsets[siteIdx];
	int argCnt = caller->callSiteCounts[siteIdx];
	int pI = 0, pF = 0, pP = 0;
	for (int i = 0; i < argCnt; i++) {
		int srcReg = caller->callArgsFlat[argOff + i];
		int pk = callee->paramKinds[i];
		if (pk == 3) {
			nextRf[pF++] = ctx->rf[srcReg];
		} else if (pk == 12) {
			nextRp[pP++] = ctx->rp[srcReg];
		} else if (pk == 2 || pk == 4) {
			nextRi[pI++] = ctx->ri[srcReg];
		}
	}
	for (int z = pI; z < callee->numLocalIntRegs; z++) nextRi[z] = 0;
	for (int z = pF; z < callee->numLocalFloatRegs; z++) nextRf[z] = 0.0;
	for (int z = pP; z < callee->numPtrRegs; z++) nextRp[z] = NULL;

	int32_t *savedRi = ctx->ri;
	double  *savedRf = ctx->rf;
	void   **savedRp = ctx->rp;
	void    *savedThis = ctx->thisObj;
	int32_t *savedTags = ctx->slotTags;
	double  *savedNums = ctx->slotNums;
	void   **savedObjs = ctx->slotObjs;
	Avm2SljitBundle *savedBundle = ctx->bundle;

	ctx->ri = nextRi;
	ctx->rf = nextRf;
	if (callee->numPtrRegs > 0) {
		ctx->rp = nextRp;
		ctx->slotObjs = tHdr->slotObjs;
	}
	ctx->thisObj  = targetObj;
	ctx->slotTags = tHdr->slotTags;
	ctx->slotNums = tHdr->slotNums;
	ctx->bundle   = tBundle;
	*depthPtr     = nextDepth;

	sljit_sw subTrap = callee->fn(ctx);
	if (callee->writesAnySlot)
		tHdr->dirtyFlag = 1;

	*depthPtr     = nextDepth - 1;
	ctx->ri       = savedRi;
	ctx->rf       = savedRf;
	if (callee->numPtrRegs > 0) {
		ctx->rp       = savedRp;
		ctx->slotObjs = savedObjs;
	}
	ctx->thisObj  = savedThis;
	ctx->slotTags = savedTags;
	ctx->slotNums = savedNums;
	ctx->bundle   = savedBundle;

	if (subTrap != 0 || *trapPtr != 0) {
		if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
		return *trapPtr;
	}

	if (dstReg >= 0) {
		if (callee->retKind == 3) {
			savedRf[dstReg] = *(double*)(ctx->vmState + 16);
		} else if (callee->retKind == 12) {
			savedRp[dstReg] = ctx->retObj;
		} else if (callee->retKind != 1) {
			savedRi[dstReg] = *(int32_t*)(ctx->vmState + 36);
		}
	}
	return 0;
}

/* =========================================================================
 * SLJIT Method Compiler (x86_64 & ARM64 Native Code Generator)
 *
 * Hardware Register Assignment (valid on Linux x64, Win64, & Android/Linux ARM64):
 *   SLJIT_S0 : Avm2SljitCtx *ctx
 *   SLJIT_S1 : int32_t gas (live gas counter in hardware register!)
 *   SLJIT_S2 : int32_t *ri (frame int register file base)
 *   SLJIT_S3..S5 : Top 3 most-accessed virtual Int registers promoted to hardware!
 *   SLJIT_R0..R3 : Scratch integer registers
 *   SLJIT_FR0..FR1 : Scratch float64 registers
 *   SLJIT_FR2..FR4 : Top 3 most-accessed virtual Float registers promoted to hardware
 *                    (flushed/reloaded around C calls; 100% hardware-resident in loops!)
 * ========================================================================= */

#define OFF_CTX_RI             ((sljit_sw)offsetof(Avm2SljitCtx, ri))
#define OFF_CTX_RF             ((sljit_sw)offsetof(Avm2SljitCtx, rf))
#define OFF_CTX_RP             ((sljit_sw)offsetof(Avm2SljitCtx, rp))
#define OFF_CTX_SLOT_TAGS      ((sljit_sw)offsetof(Avm2SljitCtx, slotTags))
#define OFF_CTX_SLOT_NUMS      ((sljit_sw)offsetof(Avm2SljitCtx, slotNums))
#define OFF_CTX_SLOT_OBJS      ((sljit_sw)offsetof(Avm2SljitCtx, slotObjs))
#define OFF_CTX_THIS_OBJ       ((sljit_sw)offsetof(Avm2SljitCtx, thisObj))
#define OFF_CTX_RET_OBJ        ((sljit_sw)offsetof(Avm2SljitCtx, retObj))
#define OFF_CTX_WROTE_OBJ_SLOT ((sljit_sw)offsetof(Avm2SljitCtx, wroteObjSlot))
#define OFF_CTX_VM_STATE       ((sljit_sw)offsetof(Avm2SljitCtx, vmState))
#define OFF_CTX_DOM_DATA       ((sljit_sw)offsetof(Avm2SljitCtx, domData))
#define OFF_CTX_VEC0_PTR       ((sljit_sw)offsetof(Avm2SljitCtx, vec0Ptr))
#define OFF_CTX_VEC1_PTR       ((sljit_sw)offsetof(Avm2SljitCtx, vec1Ptr))
#define OFF_CTX_RV_TAG         ((sljit_sw)offsetof(Avm2SljitCtx, rvTag))
#define OFF_CTX_RV_NUM         ((sljit_sw)offsetof(Avm2SljitCtx, rvNum))
#define OFF_CTX_RV_OBJ         ((sljit_sw)offsetof(Avm2SljitCtx, rvObj))
#define OFF_CTX_FIELD_HITS     ((sljit_sw)offsetof(Avm2SljitCtx, wholeFieldHits))

#define OFF_HDR_VTABLE_ID  ((sljit_sw)offsetof(Avm2ObjJitHdr, vtableId))
#define OFF_HDR_DIRTY_FLAG ((sljit_sw)offsetof(Avm2ObjJitHdr, dirtyFlag))
#define OFF_HDR_SLOT_TAGS  ((sljit_sw)offsetof(Avm2ObjJitHdr, slotTags))
#define OFF_HDR_SLOT_NUMS  ((sljit_sw)offsetof(Avm2ObjJitHdr, slotNums))
#define OFF_HDR_SLOT_OBJS  ((sljit_sw)offsetof(Avm2ObjJitHdr, slotObjs))

#define MAX_PIN_SAVED_I (SLJIT_NUMBER_OF_SAVED_REGISTERS - 3)
#define MAX_PIN_SCRATCH_I (((SLJIT_NUMBER_OF_REGISTERS - SLJIT_NUMBER_OF_SAVED_REGISTERS) >= 6) ? 3 : 2)
#define MAX_PIN_I (MAX_PIN_SAVED_I + MAX_PIN_SCRATCH_I)
#define MAX_PIN_F ((SLJIT_NUMBER_OF_FLOAT_REGISTERS >= 15) ? 13 : ((SLJIT_NUMBER_OF_FLOAT_REGISTERS > 4) ? (SLJIT_NUMBER_OF_FLOAT_REGISTERS - 2) : 2))

typedef struct PinMap {
	int numPinSavedI;
	int numPinScratchI;
	int numPinI;
	int pinVRegI[16];
	int pinHwI[16];
	int numPinF;
	int pinVRegF[16]; /* virtual float reg -> hardware SLJIT_FR(2..2+MAX_PIN_F-1) */
	const double *floatConsts;
	int floatConstCount;
	int origNF;
	int totalNF;
	const int *constPinIdxF;
} PinMap;

static int find_pin_i(const PinMap *pm, int vreg) {
	for (int i = 0; i < pm->numPinI; i++)
		if (pm->pinVRegI[i] == vreg)
			return pm->pinHwI[i];
	return -1;
}

static int find_pin_f(const PinMap *pm, int vreg) {
	for (int i = 0; i < pm->numPinF; i++)
		if (pm->pinVRegF[i] == vreg)
			return SLJIT_FR(2 + i);
	return -1;
}

static void load_vi(struct sljit_compiler *C, const PinMap *pm, int dstHw, int vreg) {
	int hw = find_pin_i(pm, vreg);
	if (hw >= 0) {
		if (hw != dstHw)
			sljit_emit_op1(C, SLJIT_MOV32, dstHw, 0, hw, 0);
	} else {
		sljit_emit_op1(C, SLJIT_MOV32, dstHw, 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)vreg * 4);
	}
}

static void store_vi(struct sljit_compiler *C, const PinMap *pm, int vreg, int srcHw) {
	int hw = find_pin_i(pm, vreg);
	if (hw >= 0) {
		if (hw != srcHw)
			sljit_emit_op1(C, SLJIT_MOV32, hw, 0, srcHw, 0);
	} else {
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S2), (sljit_sw)vreg * 4, srcHw, 0);
	}
}

/* Load rf pointer into R2 when needed to access unpinned float virtual registers */
static void load_vf(struct sljit_compiler *C, const PinMap *pm, int dstF, int vreg) {
	int hw = find_pin_f(pm, vreg);
	if (hw >= 0) {
		if (hw != dstF)
			sljit_emit_fop1(C, SLJIT_MOV_F64, dstF, 0, hw, 0);
	} else if (pm->constPinIdxF != NULL && vreg >= pm->origNF && vreg < pm->totalNF
		&& pm->constPinIdxF[vreg] >= 0 && pm->constPinIdxF[vreg] < pm->floatConstCount) {
		const double *cfp = &pm->floatConsts[pm->constPinIdxF[vreg]];
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)cfp);
		sljit_emit_fop1(C, SLJIT_MOV_F64, dstF, 0, SLJIT_MEM1(SLJIT_R2), 0);
	} else {
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RF);
		sljit_emit_fop1(C, SLJIT_MOV_F64, dstF, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vreg * 8);
	}
}

static void store_vf(struct sljit_compiler *C, const PinMap *pm, int vreg, int srcF) {
	int hw = find_pin_f(pm, vreg);
	if (hw >= 0) {
		if (hw != srcF)
			sljit_emit_fop1(C, SLJIT_MOV_F64, hw, 0, srcF, 0);
	} else {
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RF);
		sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vreg * 8, srcF, 0);
	}
}

static void load_vp(struct sljit_compiler *C, int dstHw, int vreg) {
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RP);
	sljit_emit_op1(C, SLJIT_MOV_P, dstHw, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vreg * (sljit_sw)sizeof(void*));
}

static void store_vp(struct sljit_compiler *C, int vreg, int srcHw) {
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RP);
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vreg * (sljit_sw)sizeof(void*), srcHw, 0);
}

/* Spill caller-saved pinned registers (FR2..FR14 and R3..R5) before a C helper call */
static void spill_pinned_floats(struct sljit_compiler *C, const PinMap *pm) {
	for (int i = pm->numPinSavedI; i < pm->numPinI; i++) {
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S2), (sljit_sw)pm->pinVRegI[i] * 4, pm->pinHwI[i], 0);
	}
	if (pm->numPinF == 0) return;
	int needRf = 0;
	for (int i = 0; i < pm->numPinF; i++) {
		int vf = pm->pinVRegF[i];
		if (!(pm->constPinIdxF != NULL && vf >= 0 && vf < pm->totalNF && pm->constPinIdxF[vf] >= 0)) {
			needRf = 1;
			break;
		}
	}
	if (!needRf) return;
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RF);
	for (int i = 0; i < pm->numPinF; i++) {
		int vf = pm->pinVRegF[i];
		if (pm->constPinIdxF != NULL && vf >= 0 && vf < pm->totalNF && pm->constPinIdxF[vf] >= 0)
			continue;
		sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vf * 8, SLJIT_FR(2 + i), 0);
	}
}

static void reload_pinned_floats(struct sljit_compiler *C, const PinMap *pm) {
	for (int i = pm->numPinSavedI; i < pm->numPinI; i++) {
		sljit_emit_op1(C, SLJIT_MOV32, pm->pinHwI[i], 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)pm->pinVRegI[i] * 4);
	}
	if (pm->numPinF == 0) return;
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RF);
	for (int i = 0; i < pm->numPinF; i++) {
		sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR(2 + i), 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)pm->pinVRegF[i] * 8);
	}
}

static void spill_pinned_ints(struct sljit_compiler *C, const PinMap *pm) {
	for (int i = 0; i < pm->numPinSavedI; i++) {
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S2), (sljit_sw)pm->pinVRegI[i] * 4, pm->pinHwI[i], 0);
	}
}

static void reload_pinned_ints(struct sljit_compiler *C, const PinMap *pm) {
	for (int i = 0; i < pm->numPinSavedI; i++) {
		sljit_emit_op1(C, SLJIT_MOV32, pm->pinHwI[i], 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)pm->pinVRegI[i] * 4);
	}
}

static void spill_pin_i_if(struct sljit_compiler *C, const PinMap *pm, int vreg) {
	if (vreg < 0) return;
	for (int i = 0; i < pm->numPinSavedI; i++) {
		if (pm->pinVRegI[i] == vreg) {
			sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S2), (sljit_sw)vreg * 4, pm->pinHwI[i], 0);
			return;
		}
	}
}

static void reload_pin_i_if(struct sljit_compiler *C, const PinMap *pm, int vreg) {
	if (vreg < 0) return;
	for (int i = 0; i < pm->numPinSavedI; i++) {
		if (pm->pinVRegI[i] == vreg) {
			sljit_emit_op1(C, SLJIT_MOV32, pm->pinHwI[i], 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)vreg * 4);
			return;
		}
	}
}

static sljit_s32 map_int_cc(int cc) {
	switch (cc) {
		case CC_EQ:     return SLJIT_EQUAL;
		case CC_NEQ:    return SLJIT_NOT_EQUAL;
		case CC_LT:     return SLJIT_SIG_LESS;
		case CC_LTE:    return SLJIT_SIG_LESS_EQUAL;
		case CC_GT:     return SLJIT_SIG_GREATER;
		case CC_GTE:    return SLJIT_SIG_GREATER_EQUAL;
		case CC_NOTLT:  return SLJIT_SIG_GREATER_EQUAL;
		case CC_NOTLTE: return SLJIT_SIG_GREATER;
		case CC_NOTGT:  return SLJIT_SIG_LESS_EQUAL;
		default:        return SLJIT_SIG_LESS;
	}
}

static sljit_s32 map_float_cc(int cc) {
	switch (cc) {
		case CC_EQ:     return SLJIT_ORDERED_EQUAL;
		case CC_NEQ:    return SLJIT_UNORDERED_OR_NOT_EQUAL;
		case CC_LT:     return SLJIT_ORDERED_LESS;
		case CC_LTE:    return SLJIT_ORDERED_LESS_EQUAL;
		case CC_GT:     return SLJIT_ORDERED_GREATER;
		case CC_GTE:    return SLJIT_ORDERED_GREATER_EQUAL;
		case CC_NOTLT:  return SLJIT_UNORDERED_OR_GREATER_EQUAL;
		case CC_NOTLTE: return SLJIT_UNORDERED_OR_GREATER;
		case CC_NOTGT:  return SLJIT_UNORDERED_OR_LESS_EQUAL;
		default:        return SLJIT_UNORDERED_OR_LESS;
	}
}

typedef struct JumpFix {
	struct sljit_jump *jmp;
	int targetPc;
} JumpFix;

#define BB_THIS_CAP 16
#define BB_OBJ_CAP  16
#define BB_PTR_CAP  64

typedef struct BbSlotCache {
	int nThis;
	struct { int slotId; int kind; int vreg; } thisSlots[BB_THIS_CAP];
	int nObj;
	struct { int ptrReg; int slotId; int kind; int vreg; } objSlots[BB_OBJ_CAP];
	uint8_t ptrNonNull[BB_PTR_CAP];
	uint8_t ptrDirty[BB_PTR_CAP];
} BbSlotCache;

static inline void bb_slot_clear(BbSlotCache *b) {
	b->nThis = 0;
	b->nObj = 0;
	memset(b->ptrNonNull, 0, sizeof(b->ptrNonNull));
	memset(b->ptrDirty, 0, sizeof(b->ptrDirty));
}

static inline int bb_find_this_slot(const BbSlotCache *b, int slotId, int kind) {
	for (int i = 0; i < b->nThis; i++) {
		if (b->thisSlots[i].slotId == slotId && b->thisSlots[i].kind == kind && b->thisSlots[i].vreg >= 0)
			return b->thisSlots[i].vreg;
	}
	return -1;
}

static inline void bb_invalidate_this_slot(BbSlotCache *b, int slotId) {
	for (int i = 0; i < b->nThis; i++) {
		if (b->thisSlots[i].slotId == slotId) b->thisSlots[i].vreg = -1;
	}
}

static inline void bb_record_this_slot(BbSlotCache *b, int slotId, int kind, int vreg) {
	for (int i = 0; i < b->nThis; i++) {
		if (b->thisSlots[i].slotId == slotId) {
			b->thisSlots[i].kind = kind;
			b->thisSlots[i].vreg = vreg;
			return;
		}
	}
	if (b->nThis < BB_THIS_CAP) {
		int idx = b->nThis++;
		b->thisSlots[idx].slotId = slotId;
		b->thisSlots[idx].kind = kind;
		b->thisSlots[idx].vreg = vreg;
	}
}

static inline int bb_find_obj_slot(const BbSlotCache *b, int ptrReg, int slotId, int kind) {
	for (int i = 0; i < b->nObj; i++) {
		if (b->objSlots[i].ptrReg == ptrReg && b->objSlots[i].slotId == slotId && b->objSlots[i].kind == kind && b->objSlots[i].vreg >= 0)
			return b->objSlots[i].vreg;
	}
	return -1;
}

static inline void bb_invalidate_obj_slot_aliased(BbSlotCache *b, int keepPtrReg, int slotId) {
	for (int i = 0; i < b->nObj; i++) {
		if (b->objSlots[i].slotId == slotId && b->objSlots[i].ptrReg != keepPtrReg)
			b->objSlots[i].vreg = -1;
	}
}

static inline void bb_record_obj_slot(BbSlotCache *b, int ptrReg, int slotId, int kind, int vreg) {
	for (int i = 0; i < b->nObj; i++) {
		if (b->objSlots[i].ptrReg == ptrReg && b->objSlots[i].slotId == slotId) {
			b->objSlots[i].kind = kind;
			b->objSlots[i].vreg = vreg;
			return;
		}
	}
	if (b->nObj < BB_OBJ_CAP) {
		int idx = b->nObj++;
		b->objSlots[idx].ptrReg = ptrReg;
		b->objSlots[idx].slotId = slotId;
		b->objSlots[idx].kind = kind;
		b->objSlots[idx].vreg = vreg;
	}
}

static inline void bb_invalidate_vi(BbSlotCache *b, int vreg) {
	for (int i = 0; i < b->nThis; i++)
		if (b->thisSlots[i].kind == 1 && b->thisSlots[i].vreg == vreg) b->thisSlots[i].vreg = -1;
	for (int i = 0; i < b->nObj; i++)
		if (b->objSlots[i].kind == 1 && b->objSlots[i].vreg == vreg) b->objSlots[i].vreg = -1;
}

static inline void bb_invalidate_vf(BbSlotCache *b, int vreg) {
	for (int i = 0; i < b->nThis; i++)
		if (b->thisSlots[i].kind == 2 && b->thisSlots[i].vreg == vreg) b->thisSlots[i].vreg = -1;
	for (int i = 0; i < b->nObj; i++)
		if (b->objSlots[i].kind == 2 && b->objSlots[i].vreg == vreg) b->objSlots[i].vreg = -1;
}

static inline void bb_invalidate_vp(BbSlotCache *b, int ptrReg) {
	if (ptrReg >= 0 && ptrReg < BB_PTR_CAP) {
		b->ptrNonNull[ptrReg] = 0;
		b->ptrDirty[ptrReg] = 0;
	}
	for (int i = 0; i < b->nObj; i++)
		if (b->objSlots[i].ptrReg == ptrReg) b->objSlots[i].vreg = -1;
}

static SljitMethodFn compile_reg_method(
	int methodId,
	Avm2SljitMethodMeta *meta,
	const int32_t *origCode,
	int opCount,
	const int32_t *intConsts,
	int intConstCount,
	const double *floatConsts,
	int floatConstCount,
	sljit_uw *outSize
) {
	/* Profile virtual register usage frequencies (weight loop bodies 8x) to pin top 3 Int & top 3 Float regs */
	PinMap pm;
	memset(&pm, 0, sizeof(pm));
	int nI = meta->numIntRegs;
	int nF = meta->numFloatRegs;
	int nP = meta->numPtrRegs;
	int nV = meta->numValRegs;
	int32_t *mCode = (int32_t*)malloc((size_t)(opCount > 0 ? opCount : 1) * 4 * sizeof(int32_t));
	if (!mCode) return NULL;
	if (opCount > 0) memcpy(mCode, origCode, (size_t)opCount * 4 * sizeof(int32_t));
	const int32_t *code = mCode;
	/* Pre-discover jump target PCs early so basic-block passes & PinMap share exact block boundaries */
	uint8_t *isTarget = (uint8_t*)calloc((size_t)(opCount + 1), 1);
	int hasCallOp = 0;
	for (int pc = 0; pc < opCount; pc++) {
		int op = code[pc * 4 + 0];
		int a  = code[pc * 4 + 2];
		int bc = code[pc * 4 + 3];
		if (op == ROP_LABEL) {
			isTarget[pc] = 1;
			if (bc > 0 && bc <= opCount) isTarget[bc] = 1;
		} else if (op == ROP_FRAME_GET) {
			if (bc >= 0 && bc <= opCount) isTarget[bc] = 1;
			hasCallOp = 1;
		} else if (op == ROP_JMP || op == ROP_JNZ_I || op == ROP_JZ_I) {
			if (a >= 0 && a <= opCount) isTarget[a] = 1;
		} else if (op == ROP_JCC_I || op == ROP_JCC_F || op == ROP_JCC_P) {
			int t = bc & 0x00FFFFFF;
			if (t >= 0 && t <= opCount) isTarget[t] = 1;
		} else if (op == ROP_CALL_SELF || op == ROP_CALL_OBJ || op == ROP_CALL_CLOSURE || (op >= ROP_CONST_VAL && op <= ROP_RET_V) || (op >= ROP_LATE_GET_IF && op <= ROP_LATE_SET_II)) {
			hasCallOp = 1;
		}
	}

	/* Pre-Pass A: Eliminate dead ephemeral ROP_MOV_V / ROP_BOX_I / ROP_BOX_F / ROP_BOX_O
	 * (dst >= meta->numLocalValRegs) so dead float boxes don't block Pass A int32 lowering! */
	if (nV > 0 && opCount > 0) {
		int *preReadV = (int*)malloc((size_t)nV * sizeof(int));
		if (preReadV) {
			for (int pass = 0; pass < 2; pass++) {
				memset(preReadV, 0, (size_t)nV * sizeof(int));
				for (int cs = 0; cs < meta->numCallSites; cs++) {
					int off = meta->callSiteOffsets[cs];
					int cnt = meta->callSiteCounts[cs];
					for (int k = 0; k < cnt; k++) {
						int32_t enc = meta->callArgsFlat[off + k];
						int ak = (enc >> 16) & 0xFF;
						if (ak == 13 || ak == 0) {
							int vr = enc & 0xFFFF;
							if (vr >= 0 && vr < nV) preReadV[vr]++;
						}
					}
				}
				#define PRE_USE_V(r) do { int _v = (r); if (_v >= 0 && _v < nV) preReadV[_v]++; } while (0)
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					int a   = mCode[pc * 4 + 2];
					int bc  = mCode[pc * 4 + 3];
					switch (op) {
						case ROP_MOV_V: case ROP_COERCE_O:
						case ROP_UNBOX_I: case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_UNBOX_B: case ROP_UNBOX_O:
						case ROP_COERCE_S: case ROP_CONVERT_S: case ROP_SET_SLOT_V:
						case ROP_TYPEOF_S: case ROP_IS_TYPE: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
							PRE_USE_V(a); break;
						case ROP_RET_V:
							PRE_USE_V(dst); break;
						case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I:
						case ROP_CALL_DYN:
							if (((a >> 16) & 3) == 1) PRE_USE_V(a & 0xFFFF);
							break;
						case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_PROP_SET_I:
							if (((a >> 16) & 3) == 1) PRE_USE_V(a & 0xFFFF);
							if (op == ROP_PROP_SET_V) PRE_USE_V(dst);
							break;
						case ROP_DYN_ADD: case ROP_DYN_EQ: case ROP_DYN_CMP:
							PRE_USE_V(a); PRE_USE_V(bc & 0x3FF); break;
						case ROP_LATE_GET_V:
							PRE_USE_V((a >> 16) & 0xFFFF); PRE_USE_V(a & 0xFFFF); break;
						case ROP_LATE_SET_V:
							PRE_USE_V(dst); PRE_USE_V((a >> 16) & 0xFFFF); PRE_USE_V(a & 0xFFFF); break;
						case ROP_LATE_GET_IF: case ROP_LATE_GET_II: case ROP_LATE_SET_IF: case ROP_LATE_SET_II:
							PRE_USE_V((a >> 16) & 0xFFFF); break;
						default:
							break;
					}
				}
				#undef PRE_USE_V
				int anyPreDead = 0;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					if ((op == ROP_MOV_V || op == ROP_BOX_I || op == ROP_BOX_F || op == ROP_BOX_O)
						&& dst >= meta->numLocalValRegs && dst < nV && preReadV[dst] == 0) {
						mCode[pc * 4 + 0] = ROP_NOP;
						anyPreDead = 1;
					}
				}
				if (!anyPreDead) break;
			}
			free(preReadV);
		}
	}

	/* Pass A: Truncated Float-to-Int32 Strength Reduction (I2F / MOV_F / ADD_F / SUB_F -> F2I).
	 * Exact sum/diff of <= 4096 int32 values has magnitude <= 2^43 << 2^53 (zero IEEE-754 rounding),
	 * so ToInt32(double(a) +- double(b) +- ...) is 100% bit-identical to 32-bit two's-complement ADD32/SUB32. */
	if (nF > 0 && opCount > 0 && opCount <= 4096 && nI + nF <= 1024) {
		uint8_t *badF    = (uint8_t*)calloc((size_t)nF, 1);
		uint8_t *hasDefF = (uint8_t*)calloc((size_t)nF, 1);
		uint8_t *bbDefF  = (uint8_t*)calloc((size_t)nF, 1);
		if (badF && hasDefF && bbDefF) {
			int fpIdx = 0;
			for (int p = 0; p < meta->paramCount; p++) {
				if (meta->paramKinds[p] == 3) {
					if (fpIdx < nF) badF[fpIdx] = 1;
					fpIdx++;
				}
			}
			for (int cs = 0; cs < meta->numCallSites; cs++) {
				int off = meta->callSiteOffsets[cs];
				int cnt = meta->callSiteCounts[cs];
				for (int k = 0; k < cnt; k++) {
					int32_t enc = meta->callArgsFlat[off + k];
					if (((enc >> 16) & 0xFF) == 3) {
						int fr = enc & 0xFFFF;
						if (fr >= 0 && fr < nF) badF[fr] = 1;
					}
				}
			}
			#define MARK_BAD_F(r) do { int _r = (r); if (_r >= 0 && _r < nF) badF[_r] = 1; } while (0)
			for (int pc = 0; pc < opCount; pc++) {
				if (pc == 0 || isTarget[pc]) memset(bbDefF, 0, (size_t)nF);
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				switch (op) {
					case ROP_I2F:
						if (dst >= 0 && dst < nF) { hasDefF[dst] = 1; bbDefF[dst] = 1; }
						break;
					case ROP_MOV_F:
						if (a < 0 || a >= nF || !bbDefF[a]) { MARK_BAD_F(a); MARK_BAD_F(dst); }
						else if (dst >= 0 && dst < nF) { hasDefF[dst] = 1; bbDefF[dst] = 1; }
						break;
					case ROP_ADD_F: case ROP_SUB_F:
						if (a < 0 || a >= nF || !bbDefF[a]) MARK_BAD_F(a);
						if (bc < 0 || bc >= nF || !bbDefF[bc]) MARK_BAD_F(bc);
						if (dst >= 0 && dst < nF) { hasDefF[dst] = 1; bbDefF[dst] = 1; }
						break;
					case ROP_F2I:
						if (a < 0 || a >= nF || !bbDefF[a]) MARK_BAD_F(a);
						break;
					case ROP_CONST_F: case ROP_U2F: case ROP_GET_SLOT_F: case ROP_GET_OBJ_SLOT_F:
					case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
					case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_PROP_GET_F: case ROP_LATE_GET_IF:
						MARK_BAD_F(dst);
						if (dst >= 0 && dst < nF) bbDefF[dst] = 0;
						break;
					case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
					case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
						MARK_BAD_F(dst); MARK_BAD_F(a); MARK_BAD_F(bc);
						if (dst >= 0 && dst < nF) bbDefF[dst] = 0;
						break;
					case ROP_MATH_BINARY_F:
						MARK_BAD_F(dst); MARK_BAD_F(a); MARK_BAD_F(bc & 0x00FFFFFF);
						if (dst >= 0 && dst < nF) bbDefF[dst] = 0;
						break;
					case ROP_CMP_F:
						MARK_BAD_F(a); MARK_BAD_F(bc & 0x00FFFFFF);
						break;
					case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
						MARK_BAD_F(dst); MARK_BAD_F(a);
						if (dst >= 0 && dst < nF) bbDefF[dst] = 0;
						break;
					case ROP_JCC_F:
						MARK_BAD_F(dst); MARK_BAD_F(a);
						break;
					case ROP_SET_SLOT_F: case ROP_SET_OBJ_SLOT_F:
					case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
					case ROP_BOX_F: case ROP_FRAME_CONST:
						MARK_BAD_F(a);
						break;
					case ROP_RET_F: case ROP_PROP_SET_F: case ROP_LATE_SET_IF:
						MARK_BAD_F(dst);
						break;
					case ROP_HOST_OP_F:
						MARK_BAD_F(dst); MARK_BAD_F(bc & 0xFFFF); MARK_BAD_F((bc >> 16) & 0xFFFF);
						if (dst >= 0 && dst < nF) bbDefF[dst] = 0;
						break;
					case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE: case ROP_CALL_DYN:
						MARK_BAD_F(dst);
						memset(bbDefF, 0, (size_t)nF);
						break;
					default:
						break;
				}
			}
			#undef MARK_BAD_F
			for (int f = 0; f < nF; f++)
				if (!hasDefF[f]) badF[f] = 1;
			int changed = 1;
			while (changed) {
				changed = 0;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					int a   = mCode[pc * 4 + 2];
					int bc  = mCode[pc * 4 + 3];
					if (op == ROP_MOV_F && dst >= 0 && dst < nF && a >= 0 && a < nF) {
						if (badF[dst] != badF[a]) { badF[dst] = badF[a] = 1; changed = 1; }
					} else if ((op == ROP_ADD_F || op == ROP_SUB_F) && dst >= 0 && dst < nF && a >= 0 && a < nF && bc >= 0 && bc < nF) {
						if (badF[dst] || badF[a] || badF[bc]) {
							if (!badF[dst] || !badF[a] || !badF[bc]) {
								badF[dst] = badF[a] = badF[bc] = 1;
								changed = 1;
							}
						}
					}
				}
			}
			int *mirrorI = (int*)malloc((size_t)nF * sizeof(int));
			if (mirrorI) {
				int anyLowered = 0;
				for (int f = 0; f < nF; f++) {
					if (!badF[f]) { mirrorI[f] = nI++; anyLowered = 1; }
					else mirrorI[f] = -1;
				}
				if (anyLowered) {
					meta->numIntRegs = nI;
					for (int pc = 0; pc < opCount; pc++) {
						int op  = mCode[pc * 4 + 0];
						int dst = mCode[pc * 4 + 1];
						int a   = mCode[pc * 4 + 2];
						int bc  = mCode[pc * 4 + 3];
						if (op == ROP_I2F && dst >= 0 && dst < nF && mirrorI[dst] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_I;
							mCode[pc * 4 + 1] = mirrorI[dst];
						} else if (op == ROP_MOV_F && dst >= 0 && dst < nF && mirrorI[dst] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_I;
							mCode[pc * 4 + 1] = mirrorI[dst];
							mCode[pc * 4 + 2] = mirrorI[a];
						} else if ((op == ROP_ADD_F || op == ROP_SUB_F) && dst >= 0 && dst < nF && mirrorI[dst] >= 0) {
							mCode[pc * 4 + 0] = (op == ROP_ADD_F) ? ROP_ADD_I : ROP_SUB_I;
							mCode[pc * 4 + 1] = mirrorI[dst];
							mCode[pc * 4 + 2] = mirrorI[a];
							mCode[pc * 4 + 3] = mirrorI[bc];
						} else if (op == ROP_F2I && a >= 0 && a < nF && mirrorI[a] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_I;
							mCode[pc * 4 + 2] = mirrorI[a];
						}
					}
				}
				free(mirrorI);
			}
		}
		free(badF); free(hasDefF); free(bbDefF);
	}


	/* Pass A1b: Scalar Branch-Join ValReg Unboxing (`&&`, `||`, and typed `int`/`Number` `?:` ternaries).
	 * Any ephemeral `ValReg` (`v >= meta->numLocalValRegs`) whose ONLY defs are `ROP_BOX_I(bc=BOOL)` and
	 * ONLY uses are `ROP_UNBOX_B` (or `ROP_BOX_I(INT)` -> `ROP_UNBOX_I`, or `ROP_BOX_F` -> `ROP_UNBOX_F`)
	 * is lowered directly into a pure scalar `IReg` / `FReg` (`ROP_MOV_I` / `ROP_MOV_F`)! */
	if (meta->isWholeMethod && nV > meta->numLocalValRegs && opCount > 0 && nI + 64 < 4096 && nF + 64 < 4096) {
		/* kind: 0=unused, 1=bool, 2=int, 3=float, -1=ineligible */
		int *sjKind = (int*)calloc((size_t)nV, sizeof(int));
		if (sjKind) {
			for (int v = 0; v < meta->numLocalValRegs && v < nV; v++) sjKind[v] = -1;
			for (int cs = 0; cs < meta->numCallSites; cs++) {
				int off = meta->callSiteOffsets[cs];
				int cnt = meta->callSiteCounts[cs];
				for (int k = 0; k < cnt; k++) {
					int32_t enc = meta->callArgsFlat[off + k];
					int ak = (enc >> 16) & 0xFF;
					if (ak == 13 || ak == 0) {
						int vr = enc & 0xFFFF;
						if (vr >= 0 && vr < nV) sjKind[vr] = -1;
					}
				}
			}
			#define SJ_MERGE(vr, k) do { int _v = (vr); if (_v >= 0 && _v < nV && sjKind[_v] != -1) { if (sjKind[_v] == 0) sjKind[_v] = (k); else if (sjKind[_v] != (k)) sjKind[_v] = -1; } } while (0)
			#define SJ_BAD(vr) do { int _v = (vr); if (_v >= 0 && _v < nV) sjKind[_v] = -1; } while (0)
			for (int pc = 0; pc < opCount; pc++) {
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				switch (op) {
					case ROP_BOX_I:
						SJ_MERGE(dst, (bc == AVM2_TAG_BOOL) ? 1 : ((bc == 0 || bc == AVM2_TAG_INT) ? 2 : -1));
						break;
					case ROP_BOX_F:
						SJ_MERGE(dst, 3);
						break;
					case ROP_UNBOX_B:
						SJ_MERGE(a, 1);
						break;
					case ROP_UNBOX_I:
						SJ_MERGE(a, 2);
						break;
					case ROP_UNBOX_F:
						SJ_MERGE(a, 3);
						break;
					case ROP_CONST_VAL: case ROP_BOX_O: case ROP_GET_SLOT_V:
					case ROP_LEX_GET_V: case ROP_NEW_REC: case ROP_NEW_ARR:
						SJ_BAD(dst);
						break;
					case ROP_MOV_V: case ROP_COERCE_O: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
						SJ_BAD(dst); SJ_BAD(a);
						break;
					case ROP_UNBOX_U: case ROP_UNBOX_O: case ROP_COERCE_S:
					case ROP_CONVERT_S: case ROP_SET_SLOT_V: case ROP_TYPEOF_S: case ROP_IS_TYPE:
						SJ_BAD(a);
						break;
					case ROP_RET_V:
						SJ_BAD(dst);
						break;
					case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I:
						if (op == ROP_PROP_GET_V) SJ_BAD(dst);
						if (((a >> 16) & 3) == 1) SJ_BAD(a & 0xFFFF);
						break;
					case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_PROP_SET_I:
						if (op == ROP_PROP_SET_V) SJ_BAD(dst);
						if (((a >> 16) & 3) == 1) SJ_BAD(a & 0xFFFF);
						break;
					case ROP_CALL_DYN:
						if (dst >= 0) SJ_BAD(dst);
						if (((a >> 16) & 3) == 1) SJ_BAD(a & 0xFFFF);
						break;
					case ROP_DYN_ADD:
						SJ_BAD(dst); SJ_BAD(a); SJ_BAD(bc & 0x3FF);
						break;
					case ROP_DYN_EQ: case ROP_DYN_CMP:
						SJ_BAD(a); SJ_BAD(bc & 0x3FF);
						break;
					case ROP_LATE_GET_V:
						SJ_BAD(dst); SJ_BAD((a >> 16) & 0xFFFF); SJ_BAD(a & 0xFFFF);
						break;
					case ROP_LATE_SET_V:
						SJ_BAD(dst); SJ_BAD((a >> 16) & 0xFFFF); SJ_BAD(a & 0xFFFF);
						break;
					case ROP_LATE_GET_IF: case ROP_LATE_GET_II: case ROP_LATE_SET_IF: case ROP_LATE_SET_II:
						SJ_BAD((a >> 16) & 0xFFFF);
						break;
					default:
						break;
				}
			}
			#undef SJ_MERGE
			#undef SJ_BAD
			int *sjReg = (int*)malloc((size_t)nV * sizeof(int));
			if (sjReg) {
				int anySj = 0;
				for (int v = 0; v < nV; v++) {
					if ((sjKind[v] == 1 || sjKind[v] == 2) && nI < 4090) {
						sjReg[v] = nI++;
						anySj = 1;
					} else if (sjKind[v] == 3 && nF < 4090) {
						sjReg[v] = nF++;
						anySj = 1;
					} else {
						sjReg[v] = -1;
					}
				}
				if (anySj) {
					meta->numIntRegs = nI;
					meta->numFloatRegs = nF;
					for (int pc = 0; pc < opCount; pc++) {
						int op  = mCode[pc * 4 + 0];
						int dst = mCode[pc * 4 + 1];
						int a   = mCode[pc * 4 + 2];
						if (op == ROP_BOX_I && dst >= 0 && dst < nV && sjReg[dst] >= 0) {
							if (sjKind[dst] == 1) {
								/* Normalize source int to 0/1 bool if needed? Wait: in AS3 BOX_I(bc=BOOL) only ever receives a WKBool (already 0 or 1)! */
								mCode[pc * 4 + 0] = ROP_MOV_I;
								mCode[pc * 4 + 1] = sjReg[dst];
								mCode[pc * 4 + 3] = 0;
							} else {
								mCode[pc * 4 + 0] = ROP_MOV_I;
								mCode[pc * 4 + 1] = sjReg[dst];
								mCode[pc * 4 + 3] = 0;
							}
						} else if (op == ROP_BOX_F && dst >= 0 && dst < nV && sjReg[dst] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_F;
							mCode[pc * 4 + 1] = sjReg[dst];
							mCode[pc * 4 + 3] = 0;
						} else if ((op == ROP_UNBOX_B || op == ROP_UNBOX_I) && a >= 0 && a < nV && sjReg[a] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_I;
							mCode[pc * 4 + 2] = sjReg[a];
							mCode[pc * 4 + 3] = 0;
						} else if (op == ROP_UNBOX_F && a >= 0 && a < nV && sjReg[a] >= 0) {
							mCode[pc * 4 + 0] = ROP_MOV_F;
							mCode[pc * 4 + 2] = sjReg[a];
							mCode[pc * 4 + 3] = 0;
						}
					}
				}
				free(sjReg);
			}
			free(sjKind);
		}
	}

	/* Pass A2: Intra-Basic-Block Copy Propagation & Conservative Global Dead-Copy Elimination
	 * for integer registers (ROP_MOV_I) and ephemeral whole-method value temporaries (ROP_MOV_V / redundant ROP_COERCE_O). */
	if (nI > 0 && opCount > 0) {
		int *aliasI = (int*)malloc((size_t)nI * sizeof(int));
		int *bbConstI = (int*)malloc((size_t)nI * sizeof(int));
		if (aliasI && bbConstI) {
			#define RESET_ALIAS_I() do { for (int _k = 0; _k < nI; _k++) { aliasI[_k] = _k; bbConstI[_k] = -1; } } while (0)
			#define SUB_I(r) (((r) >= 0 && (r) < nI) ? aliasI[(r)] : (r))
			#define KILL_I(w) do { int _w = (w); if (_w >= 0 && _w < nI) { aliasI[_w] = _w; bbConstI[_w] = -1; for (int _k = 0; _k < nI; _k++) if (aliasI[_k] == _w) aliasI[_k] = _k; } } while (0)
			RESET_ALIAS_I();
			for (int pc = 0; pc < opCount; pc++) {
				if (pc == 0 || isTarget[pc]) RESET_ALIAS_I();
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				switch (op) {
					case ROP_NOP: case ROP_LABEL: case ROP_GAS_CHARGE: case ROP_JMP:
					case ROP_CONST_F: case ROP_MOV_F: case ROP_ADD_F: case ROP_SUB_F:
					case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F: case ROP_NEG_F:
					case ROP_MATH_ABS_F: case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
					case ROP_MATH_UNARY_F: case ROP_MATH_BINARY_F: case ROP_JCC_F:
					case ROP_GET_SLOT_F: case ROP_SET_SLOT_F: case ROP_GET_OBJ_SLOT_F: case ROP_SET_OBJ_SLOT_F:
					case ROP_CONST_NULL: case ROP_MOV_P: case ROP_THIS_P: case ROP_CONST_OBJ:
					case ROP_GET_SLOT_O: case ROP_SET_SLOT_O: case ROP_GET_OBJ_SLOT_O: case ROP_SET_OBJ_SLOT_O:
					case ROP_JCC_P: case ROP_RET_VOID: case ROP_RET_F: case ROP_RET_O: case ROP_RET_V: case ROP_CHECK_NONNULL_P:
					case ROP_CONST_VAL: case ROP_MOV_V: case ROP_BOX_F: case ROP_BOX_O: case ROP_COERCE_O:
					case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_UNBOX_O: case ROP_COERCE_S: case ROP_CONVERT_S:
					case ROP_GET_SLOT_V: case ROP_SET_SLOT_V: case ROP_PROP_GET_V: case ROP_PROP_GET_F:
					case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_LATE_GET_V: case ROP_LATE_SET_V:
					case ROP_LEX_GET_V: case ROP_DYN_ADD: case ROP_TYPEOF_S: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
						break;
					case ROP_MOV_I: {
						int src = SUB_I(a);
						mCode[pc * 4 + 2] = src;
						if (dst == src) {
							mCode[pc * 4 + 0] = ROP_NOP;
						} else if (src >= 0 && src < nI && bbConstI[src] >= 0) {
							int cIdx = bbConstI[src];
							KILL_I(dst);
							mCode[pc * 4 + 0] = ROP_CONST_I;
							mCode[pc * 4 + 2] = cIdx;
							mCode[pc * 4 + 3] = 0;
							if (dst >= 0 && dst < nI) bbConstI[dst] = cIdx;
						} else {
							KILL_I(dst);
							if (dst >= 0 && dst < nI && src >= 0 && src < nI) aliasI[dst] = src;
						}
						break;
					}
					case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I: case ROP_MOD_I:
					case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
					case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
						mCode[pc * 4 + 2] = SUB_I(a);
						mCode[pc * 4 + 3] = SUB_I(bc);
						KILL_I(dst);
						break;
					case ROP_CMP_I: {
						int rhs = bc & 0x00FFFFFF;
						mCode[pc * 4 + 2] = SUB_I(a);
						mCode[pc * 4 + 3] = (bc & 0xFF000000) | (SUB_I(rhs) & 0x00FFFFFF);
						KILL_I(dst);
						break;
					}
					case ROP_JCC_I:
						mCode[pc * 4 + 1] = SUB_I(dst);
						mCode[pc * 4 + 2] = SUB_I(a);
						break;
					case ROP_JNZ_I: case ROP_JZ_I: case ROP_RET_I: case ROP_PROP_SET_I:
						mCode[pc * 4 + 1] = SUB_I(dst);
						break;
					case ROP_NEG_I: case ROP_BITNOT_I: case ROP_NOT_B:
					case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
					case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
					case ROP_VEC_GET_I: case ROP_ARR_GET_I:
						mCode[pc * 4 + 2] = SUB_I(a);
						KILL_I(dst);
						break;
					case ROP_I2F: case ROP_U2F: case ROP_BOX_I:
					case ROP_SET_SLOT_I: case ROP_SET_OBJ_SLOT_I:
					case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
						mCode[pc * 4 + 2] = SUB_I(a);
						break;
					case ROP_MOPS_SI8: case ROP_MOPS_SI16: case ROP_MOPS_SI32:
					case ROP_VEC_SET_I: case ROP_ARR_SET_I:
						mCode[pc * 4 + 1] = SUB_I(dst);
						mCode[pc * 4 + 2] = SUB_I(a);
						break;
					case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
						mCode[pc * 4 + 1] = SUB_I(dst);
						break;
					case ROP_CONST_I:
						KILL_I(dst);
						if (dst >= 0 && dst < nI) bbConstI[dst] = a;
						break;
					case ROP_INCR_I: case ROP_DECR_I: case ROP_F2I:
					case ROP_CMP_F: case ROP_CMP_P: case ROP_GET_SLOT_I: case ROP_GET_OBJ_SLOT_I:
					case ROP_VEC_LEN: case ROP_UNBOX_I: case ROP_UNBOX_B: case ROP_PROP_GET_I:
					case ROP_DYN_EQ: case ROP_DYN_CMP: case ROP_STR_EQ: case ROP_IS_TYPE:
						KILL_I(dst);
						break;
					case ROP_LATE_GET_IF: case ROP_LATE_SET_IF:
						mCode[pc * 4 + 2] = (a & ~0xFFFF) | (SUB_I(a & 0xFFFF) & 0xFFFF);
						break;
					case ROP_LATE_GET_II:
						mCode[pc * 4 + 2] = (a & ~0xFFFF) | (SUB_I(a & 0xFFFF) & 0xFFFF);
						KILL_I(dst);
						break;
					case ROP_LATE_SET_II:
						mCode[pc * 4 + 1] = SUB_I(dst);
						mCode[pc * 4 + 2] = (a & ~0xFFFF) | (SUB_I(a & 0xFFFF) & 0xFFFF);
						break;
					default:
						RESET_ALIAS_I();
						break;
				}
			}
			#undef RESET_ALIAS_I
			#undef SUB_I
			#undef KILL_I
		}
		free(aliasI);
		free(bbConstI);
		/* Conservative global dead ROP_MOV_I elimination (2 passes) */
		int *readI = (int*)malloc((size_t)nI * sizeof(int));
		if (readI) {
			for (int pass = 0; pass < 2; pass++) {
				memset(readI, 0, (size_t)nI * sizeof(int));
				for (int cs = 0; cs < meta->numCallSites; cs++) {
					int off = meta->callSiteOffsets[cs];
					int cnt = meta->callSiteCounts[cs];
					for (int k = 0; k < cnt; k++) {
						int32_t enc = meta->callArgsFlat[off + k];
						if (meta->isWholeMethod) {
							int ak = (enc >> 16) & 0xFF;
							if (ak == 2 || ak == 4) {
								int ir = enc & 0xFFFF;
								if (ir >= 0 && ir < nI) readI[ir]++;
							}
						} else if (enc >= 0 && enc < nI) {
							readI[enc]++;
						}
					}
				}
				#define USE_I(r) do { int _i = (r); if (_i >= 0 && _i < nI) readI[_i]++; } while (0)
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					int a   = mCode[pc * 4 + 2];
					int bc  = mCode[pc * 4 + 3];
					switch (op) {
						case ROP_NOP: case ROP_LABEL: case ROP_GAS_CHARGE: case ROP_JMP:
						case ROP_CONST_I: case ROP_CONST_F: case ROP_MOV_F:
						case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
						case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
						case ROP_MATH_UNARY_F: case ROP_MATH_BINARY_F: case ROP_CMP_F: case ROP_JCC_F:
						case ROP_F2I: case ROP_GET_SLOT_I: case ROP_GET_SLOT_F: case ROP_SET_SLOT_F:
						case ROP_GET_OBJ_SLOT_I: case ROP_GET_OBJ_SLOT_F: case ROP_SET_OBJ_SLOT_F:
						case ROP_VEC_LEN: case ROP_RET_VOID: case ROP_RET_F: case ROP_RET_O: case ROP_RET_V: case ROP_CHECK_NONNULL_P:
						case ROP_CONST_NULL: case ROP_MOV_P: case ROP_THIS_P: case ROP_CONST_OBJ:
						case ROP_GET_SLOT_O: case ROP_SET_SLOT_O: case ROP_GET_OBJ_SLOT_O: case ROP_SET_OBJ_SLOT_O:
						case ROP_CMP_P: case ROP_JCC_P: case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE:
						case ROP_CONST_VAL: case ROP_MOV_V: case ROP_BOX_F: case ROP_BOX_O: case ROP_COERCE_O:
						case ROP_UNBOX_I: case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_UNBOX_B: case ROP_UNBOX_O:
						case ROP_COERCE_S: case ROP_CONVERT_S: case ROP_GET_SLOT_V: case ROP_SET_SLOT_V:
						case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I:
						case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_LATE_GET_V: case ROP_LATE_SET_V:
						case ROP_LEX_GET_V: case ROP_DYN_ADD: case ROP_NEW_REC: case ROP_NEW_ARR:
						case ROP_DYN_EQ: case ROP_DYN_CMP: case ROP_CALL_DYN: case ROP_STR_EQ:
						case ROP_TYPEOF_S: case ROP_IS_TYPE: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
							break;
						case ROP_MOV_I: case ROP_NEG_I: case ROP_BITNOT_I: case ROP_NOT_B:
						case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
						case ROP_I2F: case ROP_U2F: case ROP_BOX_I:
						case ROP_SET_SLOT_I: case ROP_SET_OBJ_SLOT_I:
						case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
						case ROP_MOPS_LF32: case ROP_MOPS_LF64:
						case ROP_VEC_GET_I: case ROP_VEC_GET_F: case ROP_ARR_GET_I:
							USE_I(a); break;
						case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I: case ROP_MOD_I:
						case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
						case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
							USE_I(a); USE_I(bc); break;
						case ROP_CMP_I:
							USE_I(a); USE_I(bc & 0x00FFFFFF); break;
						case ROP_JCC_I: case ROP_MOPS_SI8: case ROP_MOPS_SI16: case ROP_MOPS_SI32:
						case ROP_VEC_SET_I: case ROP_ARR_SET_I:
							USE_I(dst); USE_I(a); break;
						case ROP_INCR_I: case ROP_DECR_I: case ROP_JNZ_I: case ROP_JZ_I:
						case ROP_RET_I: case ROP_PROP_SET_I:
						case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
							USE_I(dst); break;
						case ROP_LATE_GET_IF: case ROP_LATE_GET_II: case ROP_LATE_SET_IF:
							USE_I(a & 0xFFFF); break;
						case ROP_LATE_SET_II:
							USE_I(dst); USE_I(a & 0xFFFF); break;
						default:
							USE_I(dst); USE_I(a); USE_I(bc & 0x00FFFFFF); break;
					}
				}
				#undef USE_I
				int anyDead = 0;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					if (op == ROP_MOV_I && dst >= 0 && dst < nI && readI[dst] == 0) {
						mCode[pc * 4 + 0] = ROP_NOP;
						anyDead = 1;
					}
				}
				if (!anyDead) break;
			}
			free(readI);
		}
	}


	/* Pass A2a: SSA Float Constant Splitting for Multi-Def Float Registers
	 * Splits ROP_CONST_F on multi-assigned float registers into dedicated read-only constant vregs
	 * (origNF .. nF-1), enabling Pass A2b copy propagation + prologue XMM pinning / direct mem operands! */
	int origNF = nF;
	int splitConstVRegF[64];
	for (int ci = 0; ci < 64; ci++) splitConstVRegF[ci] = -1;
	if (floatConstCount > 0 && floatConstCount <= 64 && opCount > 0 && nF + floatConstCount < 4096) {
		int *defCntF = nF > 0 ? (int*)calloc((size_t)nF, sizeof(int)) : NULL;
		if (defCntF || nF == 0) {
			int fpCur0 = 0;
			for (int p = 0; p < meta->paramCount; p++) {
				if (meta->paramKinds[p] == 3 && fpCur0 < nF) defCntF[fpCur0++] = 2;
			}
			for (int pc = 0; pc < opCount; pc++) {
				int op = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				switch (op) {
					case ROP_CONST_F: case ROP_MOV_F: case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
					case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
					case ROP_MATH_MIN_F: case ROP_MATH_MAX_F: case ROP_MATH_BINARY_F:
					case ROP_I2F: case ROP_U2F: case ROP_GET_SLOT_F: case ROP_GET_OBJ_SLOT_F:
					case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
					case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_PROP_GET_F: case ROP_LATE_GET_IF:
					case ROP_HOST_OP_F:
						if (defCntF && dst >= 0 && dst < origNF) defCntF[dst]++;
						break;
					default:
						break;
				}
			}
			int anySplitF = 0;
			for (int pc = 0; pc < opCount; pc++) {
				if (mCode[pc * 4 + 0] == ROP_CONST_F) {
					int dst = mCode[pc * 4 + 1];
					int cIdx = mCode[pc * 4 + 2];
					if (dst >= 0 && dst < origNF && cIdx >= 0 && cIdx < floatConstCount && defCntF && defCntF[dst] > 1) {
						int cvr = splitConstVRegF[cIdx];
						if (cvr < 0) {
							cvr = nF++;
							splitConstVRegF[cIdx] = cvr;
							anySplitF = 1;
						}
						mCode[pc * 4 + 0] = ROP_MOV_F;
						mCode[pc * 4 + 2] = cvr;
						mCode[pc * 4 + 3] = 0;
					}
				}
			}
			if (anySplitF) meta->numFloatRegs = nF;
			free(defCntF);
		}
	}

	/* Pass A2b: Intra-Basic-Block Float Copy Propagation & Global Dead ROP_MOV_F Elimination */
	if (nF > 0 && opCount > 0) {
		int *aliasF = (int*)malloc((size_t)nF * sizeof(int));
		if (aliasF) {
			#define RESET_ALIAS_F() do { for (int _k = 0; _k < nF; _k++) aliasF[_k] = _k; } while (0)
			#define SUB_F(r) (((r) >= 0 && (r) < nF) ? aliasF[(r)] : (r))
			#define KILL_F(w) do { int _w = (w); if (_w >= 0 && _w < nF) { aliasF[_w] = _w; for (int _k = 0; _k < nF; _k++) if (aliasF[_k] == _w) aliasF[_k] = _k; } } while (0)
			RESET_ALIAS_F();
			for (int pc = 0; pc < opCount; pc++) {
				if (pc == 0 || isTarget[pc]) RESET_ALIAS_F();
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				switch (op) {
					case ROP_MOV_F: {
						int src = SUB_F(a);
						mCode[pc * 4 + 2] = src;
						if (dst == src) {
							mCode[pc * 4 + 0] = ROP_NOP;
						} else {
							KILL_F(dst);
							if (dst >= 0 && dst < nF && src >= 0 && src < nF) aliasF[dst] = src;
						}
						break;
					}
					case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
					case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
						mCode[pc * 4 + 2] = SUB_F(a);
						mCode[pc * 4 + 3] = SUB_F(bc);
						KILL_F(dst);
						break;
					case ROP_MATH_BINARY_F: {
						int rhsF = bc & 0x00FFFFFF;
						mCode[pc * 4 + 2] = SUB_F(a);
						mCode[pc * 4 + 3] = (bc & 0xFF000000) | (SUB_F(rhsF) & 0x00FFFFFF);
						KILL_F(dst);
						break;
					}
					case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
						mCode[pc * 4 + 2] = SUB_F(a);
						KILL_F(dst);
						break;
					case ROP_CMP_F: {
						int rhsF = bc & 0x00FFFFFF;
						mCode[pc * 4 + 2] = SUB_F(a);
						mCode[pc * 4 + 3] = (bc & 0xFF000000) | (SUB_F(rhsF) & 0x00FFFFFF);
						break;
					}
					case ROP_JCC_F:
						mCode[pc * 4 + 1] = SUB_F(dst);
						mCode[pc * 4 + 2] = SUB_F(a);
						break;
					case ROP_F2I: case ROP_SET_SLOT_F: case ROP_SET_OBJ_SLOT_F:
					case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
					case ROP_BOX_F: case ROP_FRAME_CONST:
						mCode[pc * 4 + 2] = SUB_F(a);
						break;
					case ROP_RET_F: case ROP_PROP_SET_F: case ROP_LATE_SET_IF:
						mCode[pc * 4 + 1] = SUB_F(dst);
						break;
					case ROP_CONST_F: case ROP_I2F: case ROP_U2F:
					case ROP_GET_SLOT_F: case ROP_GET_OBJ_SLOT_F:
					case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
					case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_PROP_GET_F: case ROP_LATE_GET_IF:
					case ROP_HOST_OP_F:
						KILL_F(dst);
						break;
					case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE:
					case ROP_CALL_DYN: case ROP_NEW_REC: case ROP_NEW_ARR:
						RESET_ALIAS_F();
						break;
					default:
						break;
				}
			}
			#undef RESET_ALIAS_F
			#undef SUB_F
			#undef KILL_F
			free(aliasF);
		}
		int *readF = (int*)malloc((size_t)nF * sizeof(int));
		if (readF) {
			for (int pass = 0; pass < 2; pass++) {
				memset(readF, 0, (size_t)nF * sizeof(int));
				for (int cs = 0; cs < meta->numCallSites; cs++) {
					int off = meta->callSiteOffsets[cs];
					int cnt = meta->callSiteCounts[cs];
					for (int k = 0; k < cnt; k++) {
						int32_t enc = meta->callArgsFlat[off + k];
						if (meta->isWholeMethod) {
							if (((enc >> 16) & 0xFF) == 3) {
								int fr = enc & 0xFFFF;
								if (fr >= 0 && fr < nF) readF[fr]++;
							}
						} else if (enc >= 0 && enc < nF) {
							readF[enc]++;
						}
					}
				}
				#define USE_F(r) do { int _f = (r); if (_f >= 0 && _f < nF) readF[_f]++; } while (0)
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					int a   = mCode[pc * 4 + 2];
					int bc  = mCode[pc * 4 + 3];
					switch (op) {
						case ROP_MOV_F: case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
						case ROP_F2I: case ROP_SET_SLOT_F: case ROP_SET_OBJ_SLOT_F:
						case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
						case ROP_BOX_F: case ROP_FRAME_CONST:
							USE_F(a); break;
						case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
						case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
							USE_F(a); USE_F(bc); break;
						case ROP_MATH_BINARY_F: case ROP_CMP_F:
							USE_F(a); USE_F(bc & 0x00FFFFFF); break;
						case ROP_HOST_OP_F:
							USE_F(bc & 0xFFFF); USE_F((bc >> 16) & 0xFFFF); break;
						case ROP_JCC_F:
							USE_F(dst); USE_F(a); break;
						case ROP_RET_F: case ROP_PROP_SET_F: case ROP_LATE_SET_IF:
							USE_F(dst); break;
						default:
							break;
					}
				}
				#undef USE_F
				int anyDeadF = 0;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					if (op == ROP_MOV_F && dst >= 0 && dst < nF && readF[dst] == 0) {
						mCode[pc * 4 + 0] = ROP_NOP;
						anyDeadF = 1;
					}
				}
				if (!anyDeadF) break;
			}
			free(readF);
		}
	}

	/* Pass A3: Dynamic Value Register Copy Propagation (ROP_MOV_V) & Redundant ROP_COERCE_O Elimination */
	if (meta->isWholeMethod && nV > 0 && opCount > 0) {
		int *aliasV = (int*)malloc((size_t)nV * sizeof(int));
		uint8_t *knownObjV = (uint8_t*)calloc((size_t)nV, 1);
		if (aliasV && knownObjV) {
			#define RESET_V() do { for (int _k = 0; _k < nV; _k++) { aliasV[_k] = _k; knownObjV[_k] = 0; } } while (0)
			#define SUB_V(r) (((r) >= 0 && (r) < nV) ? aliasV[(r)] : (r))
			#define KILL_V(w, isObj) do { int _w = (w); if (_w >= 0 && _w < nV) { aliasV[_w] = _w; knownObjV[_w] = (isObj); for (int _k = 0; _k < nV; _k++) if (aliasV[_k] == _w) aliasV[_k] = _k; } } while (0)
			RESET_V();
			for (int pc = 0; pc < opCount; pc++) {
				if (pc == 0 || isTarget[pc]) RESET_V();
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				if (op == ROP_COERCE_O) {
					int src = SUB_V(a);
					mCode[pc * 4 + 2] = src;
					if (src >= 0 && src < nV && knownObjV[src]) {
						op = ROP_MOV_V;
						mCode[pc * 4 + 0] = ROP_MOV_V;
						a = src;
					} else {
						KILL_V(dst, 1);
						continue;
					}
				}
				switch (op) {
					case ROP_MOV_V: {
						int src = SUB_V(a);
						mCode[pc * 4 + 2] = src;
						if (dst == src) {
							mCode[pc * 4 + 0] = ROP_NOP;
						} else {
							uint8_t ko = (src >= 0 && src < nV) ? knownObjV[src] : 0;
							KILL_V(dst, ko);
							if (dst >= 0 && dst < nV && src >= 0 && src < nV) aliasV[dst] = src;
						}
						break;
					}
					case ROP_CONST_VAL:
						KILL_V(dst, (a == AVM2_TAG_NULL || a == AVM2_TAG_OBJ) ? 1 : 0);
						break;
					case ROP_BOX_O: case ROP_NEW_REC: case ROP_NEW_ARR:
						KILL_V(dst, 1);
						break;
					case ROP_BOX_I: case ROP_BOX_F: case ROP_GET_SLOT_V: case ROP_LEX_GET_V:
						KILL_V(dst, 0);
						break;
					case ROP_UNBOX_I: case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_UNBOX_B: case ROP_UNBOX_O:
					case ROP_COERCE_S: case ROP_CONVERT_S: case ROP_SET_SLOT_V: case ROP_TYPEOF_S: case ROP_IS_TYPE:
						mCode[pc * 4 + 2] = SUB_V(a);
						break;
					case ROP_AS_TYPE: case ROP_COERCE_TYPE:
						mCode[pc * 4 + 2] = SUB_V(a);
						KILL_V(dst, 0);
						break;
					case ROP_RET_V:
						mCode[pc * 4 + 1] = SUB_V(dst);
						break;
					case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I: {
						if (((a >> 16) & 3) == 1) {
							int rv = SUB_V(a & 0xFFFF);
							mCode[pc * 4 + 2] = (a & ~0xFFFF) | (rv & 0xFFFF);
						}
						if (op == ROP_PROP_GET_V) KILL_V(dst, 0);
						break;
					}
					case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_PROP_SET_I: {
						if (((a >> 16) & 3) == 1) {
							int rv = SUB_V(a & 0xFFFF);
							mCode[pc * 4 + 2] = (a & ~0xFFFF) | (rv & 0xFFFF);
						}
						if (op == ROP_PROP_SET_V) mCode[pc * 4 + 1] = SUB_V(dst);
						break;
					}
					case ROP_DYN_ADD: {
						int lhs = SUB_V(a);
						int rhs = SUB_V(bc & 0x3FF);
						mCode[pc * 4 + 2] = lhs;
						if (rhs >= 0 && rhs < 1024) mCode[pc * 4 + 3] = (bc & ~0x3FF) | rhs;
						KILL_V(dst, 0);
						break;
					}
					case ROP_DYN_EQ: case ROP_DYN_CMP: {
						int lhs = SUB_V(a);
						int rhs = SUB_V(bc & 0x3FF);
						mCode[pc * 4 + 2] = lhs;
						if (rhs >= 0 && rhs < 1024) mCode[pc * 4 + 3] = (bc & ~0x3FF) | rhs;
						break;
					}
					case ROP_LATE_GET_V: {
						int rv = SUB_V((a >> 16) & 0xFFFF);
						int kv = SUB_V(a & 0xFFFF);
						mCode[pc * 4 + 2] = ((rv & 0xFFFF) << 16) | (kv & 0xFFFF);
						KILL_V(dst, 0);
						break;
					}
					case ROP_LATE_SET_V: {
						int rv = SUB_V((a >> 16) & 0xFFFF);
						int kv = SUB_V(a & 0xFFFF);
						mCode[pc * 4 + 2] = ((rv & 0xFFFF) << 16) | (kv & 0xFFFF);
						mCode[pc * 4 + 1] = SUB_V(dst);
						break;
					}
					case ROP_LATE_GET_IF: case ROP_LATE_GET_II: case ROP_LATE_SET_IF: case ROP_LATE_SET_II: {
						int rv = SUB_V((a >> 16) & 0xFFFF);
						mCode[pc * 4 + 2] = ((rv & 0xFFFF) << 16) | (a & 0xFFFF);
						break;
					}
					case ROP_CALL_DYN:
						RESET_V();
						break;
					default:
						break;
				}
			}
			#undef RESET_V
			#undef SUB_V
			#undef KILL_V
		}
		free(aliasV); free(knownObjV);
		/* Eliminate dead ROP_MOV_V into ephemeral stack temporaries (dst >= meta->numLocalValRegs) */
		int *readV = (int*)malloc((size_t)nV * sizeof(int));
		if (readV) {
			for (int pass = 0; pass < 2; pass++) {
				memset(readV, 0, (size_t)nV * sizeof(int));
				for (int cs = 0; cs < meta->numCallSites; cs++) {
					int off = meta->callSiteOffsets[cs];
					int cnt = meta->callSiteCounts[cs];
					for (int k = 0; k < cnt; k++) {
						int32_t enc = meta->callArgsFlat[off + k];
						int ak = (enc >> 16) & 0xFF;
						if (ak == 13 || ak == 0) {
							int vr = enc & 0xFFFF;
							if (vr >= 0 && vr < nV) readV[vr]++;
						}
					}
				}
				#define USE_V(r) do { int _v = (r); if (_v >= 0 && _v < nV) readV[_v]++; } while (0)
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					int a   = mCode[pc * 4 + 2];
					int bc  = mCode[pc * 4 + 3];
					switch (op) {
						case ROP_MOV_V: case ROP_COERCE_O:
						case ROP_UNBOX_I: case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_UNBOX_B: case ROP_UNBOX_O:
						case ROP_COERCE_S: case ROP_CONVERT_S: case ROP_SET_SLOT_V:
						case ROP_TYPEOF_S: case ROP_IS_TYPE: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
							USE_V(a); break;
						case ROP_RET_V:
							USE_V(dst); break;
						case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I:
						case ROP_CALL_DYN:
							if (((a >> 16) & 3) == 1) USE_V(a & 0xFFFF);
							break;
						case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_PROP_SET_I:
							if (((a >> 16) & 3) == 1) USE_V(a & 0xFFFF);
							if (op == ROP_PROP_SET_V) USE_V(dst);
							break;
						case ROP_DYN_ADD: case ROP_DYN_EQ: case ROP_DYN_CMP:
							USE_V(a); USE_V(bc & 0x3FF); break;
						case ROP_LATE_GET_V:
							USE_V((a >> 16) & 0xFFFF); USE_V(a & 0xFFFF); break;
						case ROP_LATE_SET_V:
							USE_V(dst); USE_V((a >> 16) & 0xFFFF); USE_V(a & 0xFFFF); break;
						case ROP_LATE_GET_IF: case ROP_LATE_GET_II: case ROP_LATE_SET_IF: case ROP_LATE_SET_II:
							USE_V((a >> 16) & 0xFFFF); break;
						default:
							break;
					}
				}
				#undef USE_V
				int anyDeadV = 0;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = mCode[pc * 4 + 0];
					int dst = mCode[pc * 4 + 1];
					if ((op == ROP_MOV_V || op == ROP_BOX_I || op == ROP_BOX_F || op == ROP_BOX_O) && dst >= meta->numLocalValRegs && dst < nV && readV[dst] == 0) {
						mCode[pc * 4 + 0] = ROP_NOP;
						anyDeadV = 1;
					}
				}
				if (!anyDeadV) break;
			}
			free(readV);
		}
	}

	/* Pass B: Eliminate dead pure ROP_CONST_OBJ / ROP_MOV_P pointer defs (e.g. compile-time-consumed literal keys) */
	if (nP > 0 && opCount > 0) {
		int *readP = (int*)calloc((size_t)nP, sizeof(int));
		if (readP) {
			for (int cs = 0; cs < meta->numCallSites; cs++) {
				int off = meta->callSiteOffsets[cs];
				int cnt = meta->callSiteCounts[cs];
				for (int k = 0; k < cnt; k++) {
					int32_t enc = meta->callArgsFlat[off + k];
					if (((enc >> 16) & 0xFF) == 12) {
						int pr = enc & 0xFFFF;
						if (pr >= 0 && pr < nP) readP[pr]++;
					}
				}
			}
			#define USE_P(r) do { int _p = (r); if (_p >= 0 && _p < nP) readP[_p]++; } while (0)
			for (int pc = 0; pc < opCount; pc++) {
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				int a   = mCode[pc * 4 + 2];
				int bc  = mCode[pc * 4 + 3];
				switch (op) {
					case ROP_MOV_P: case ROP_SET_SLOT_O:
					case ROP_GET_OBJ_SLOT_I: case ROP_GET_OBJ_SLOT_F: case ROP_GET_OBJ_SLOT_O:
					case ROP_CALL_OBJ: case ROP_CALL_CLOSURE: case ROP_BOX_O:
						USE_P(a); break;
					case ROP_SET_OBJ_SLOT_I: case ROP_SET_OBJ_SLOT_F: case ROP_RET_O: case ROP_CHECK_NONNULL_P:
						USE_P(dst); break;
					case ROP_SET_OBJ_SLOT_O:
						USE_P(dst); USE_P(a); break;
					case ROP_CMP_P: case ROP_STR_EQ:
						USE_P(a); USE_P(bc & 0x00FFFFFF); break;
					case ROP_JCC_P:
						USE_P(dst); USE_P(a); break;
					case ROP_PROP_GET_V: case ROP_PROP_GET_F: case ROP_PROP_GET_I:
					case ROP_PROP_SET_V: case ROP_PROP_SET_F: case ROP_PROP_SET_I:
					case ROP_CALL_DYN:
						if (((a >> 16) & 3) == 0) USE_P(a & 0xFFFF);
						break;
					default:
						break;
				}
			}
			#undef USE_P
			for (int pc = 0; pc < opCount; pc++) {
				int op  = mCode[pc * 4 + 0];
				int dst = mCode[pc * 4 + 1];
				if (op == ROP_CONST_OBJ && dst >= 0 && dst < nP && readP[dst] == 0) {
					mCode[pc * 4 + 0] = ROP_NOP;
				}
			}
			free(readP);
		}
	}

	/* Identify virtual int regs that are pure single-basic-block immediate constants */
	uint8_t *pureBbImm = nI > 0 ? (uint8_t*)calloc((size_t)nI, 1) : NULL;
	uint8_t *onlyConstDef = nI > 0 ? (uint8_t*)calloc((size_t)nI, 1) : NULL;
	if (nI > 0 && pureBbImm && onlyConstDef) {
		int *constDefs = (int*)calloc((size_t)nI, sizeof(int));
		int *otherDefs = (int*)calloc((size_t)nI, sizeof(int));
		uint8_t *seenBeforeDef = (uint8_t*)calloc((size_t)nI, 1);
		uint8_t *bbDef = (uint8_t*)calloc((size_t)nI, 1);
		uint8_t *badImmUse = (uint8_t*)calloc((size_t)nI, 1);
		#define READ_NON_IMM(r) do { if ((r) >= 0 && (r) < nI) { if (constDefs[(r)] == 0 && otherDefs[(r)] == 0) seenBeforeDef[(r)] = 1; badImmUse[(r)] = 1; } } while(0)
		#define READ_IMM_OK(r)  do { if ((r) >= 0 && (r) < nI) { if (constDefs[(r)] == 0 && otherDefs[(r)] == 0) seenBeforeDef[(r)] = 1; if (!bbDef[(r)]) badImmUse[(r)] = 1; } } while(0)
		#define WRITE_NON_CONST(r) do { if ((r) >= 0 && (r) < nI) { otherDefs[(r)]++; bbDef[(r)] = 0; } } while(0)
		for (int pc = 0; pc < opCount; pc++) {
			if (pc == 0 || isTarget[pc]) memset(bbDef, 0, (size_t)nI);
			int op  = code[pc * 4 + 0];
			int dst = code[pc * 4 + 1];
			int a   = code[pc * 4 + 2];
			int bc  = code[pc * 4 + 3];
			switch (op) {
				case ROP_CONST_I:
					if (dst >= 0 && dst < nI) { constDefs[dst]++; bbDef[dst] = 1; }
					break;
				case ROP_ADD_I: case ROP_SUB_I:
				case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
				case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
					READ_NON_IMM(a); READ_IMM_OK(bc); WRITE_NON_CONST(dst); break;
				case ROP_MUL_I:
					READ_NON_IMM(a); READ_NON_IMM(bc); WRITE_NON_CONST(dst); break;
				case ROP_MOD_I:
					READ_NON_IMM(a); READ_IMM_OK(bc); WRITE_NON_CONST(dst); break;
				case ROP_CMP_I:
					READ_NON_IMM(a); READ_IMM_OK(bc & 0x00FFFFFF); WRITE_NON_CONST(dst); break;
				case ROP_JCC_I:
					READ_NON_IMM(dst); READ_IMM_OK(a); break;
				case ROP_MOV_I: case ROP_NEG_I: case ROP_BITNOT_I: case ROP_NOT_B:
				case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
				case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
				case ROP_VEC_GET_I: case ROP_ARR_GET_I:
					READ_NON_IMM(a); WRITE_NON_CONST(dst); break;
				case ROP_INCR_I: case ROP_DECR_I:
					READ_NON_IMM(dst); WRITE_NON_CONST(dst); break;
				case ROP_JNZ_I: case ROP_JZ_I: case ROP_RET_I:
					READ_NON_IMM(dst); break;
				case ROP_SET_SLOT_I: case ROP_SET_OBJ_SLOT_I:
					READ_NON_IMM(a); break;
				case ROP_MOPS_SI8: case ROP_MOPS_SI16: case ROP_MOPS_SI32:
				case ROP_VEC_SET_I: case ROP_ARR_SET_I:
					READ_NON_IMM(dst); READ_NON_IMM(a); break;
				case ROP_I2F: case ROP_U2F: case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
					READ_NON_IMM(a); break;
				case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
					READ_NON_IMM(dst); break;
				case ROP_GET_SLOT_I: case ROP_GET_OBJ_SLOT_I: case ROP_VEC_LEN:
				case ROP_F2I: case ROP_CMP_F: case ROP_CMP_P:
					WRITE_NON_CONST(dst); break;
				case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE:
				case ROP_CALL_DYN:
					WRITE_NON_CONST(dst); memset(bbDef, 0, (size_t)nI); break;
				case ROP_BOX_I: case ROP_PROP_SET_I:
					READ_NON_IMM(op == ROP_BOX_I ? a : dst); break;
				case ROP_UNBOX_I: case ROP_UNBOX_B: case ROP_PROP_GET_I:
				case ROP_DYN_EQ: case ROP_DYN_CMP: case ROP_STR_EQ: case ROP_IS_TYPE:
					WRITE_NON_CONST(dst); break;
				case ROP_LATE_GET_IF: case ROP_LATE_SET_IF:
					READ_NON_IMM(a & 0xFFFF); break;
				case ROP_LATE_GET_II:
					READ_NON_IMM(a & 0xFFFF); WRITE_NON_CONST(dst); break;
				case ROP_LATE_SET_II:
					READ_NON_IMM(dst); READ_NON_IMM(a & 0xFFFF); break;
				default:
					break;
			}
		}
		#undef READ_NON_IMM
		#undef READ_IMM_OK
		#undef WRITE_NON_CONST
		for (int r = 0; r < nI; r++) {
			if (constDefs[r] > 0 && otherDefs[r] == 0 && !seenBeforeDef[r]) {
				onlyConstDef[r] = 1;
				if (!hasCallOp && !badImmUse[r]) pureBbImm[r] = 1;
			}
		}
		free(constDefs); free(otherDefs); free(seenBeforeDef); free(bbDef); free(badImmUse);
	}

	/* Pass C: Intra-Basic-Block Trap-Free ROP_GAS_CHARGE Coalescing */
	{
		int lastGasPc = -1;
		for (int pc = 0; pc < opCount; pc++) {
			if (pc == 0 || isTarget[pc]) lastGasPc = -1;
			int op = mCode[pc * 4 + 0];
			if (op == ROP_GAS_CHARGE) {
				if (lastGasPc >= 0) {
					mCode[lastGasPc * 4 + 2] += mCode[pc * 4 + 2];
					mCode[pc * 4 + 0] = ROP_NOP;
				} else {
					lastGasPc = pc;
				}
				continue;
			}
			switch (op) {
				case ROP_NOP:
				case ROP_CONST_I: case ROP_CONST_F: case ROP_CONST_NULL: case ROP_CONST_OBJ: case ROP_CONST_VAL:
				case ROP_MOV_I: case ROP_MOV_F: case ROP_MOV_P: case ROP_MOV_V: case ROP_THIS_P:
				case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I:
				case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
				case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
				case ROP_NEG_I: case ROP_BITNOT_I: case ROP_NOT_B:
				case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
				case ROP_INCR_I: case ROP_DECR_I:
				case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F:
				case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
				case ROP_I2F: case ROP_U2F: case ROP_F2I:
				case ROP_CMP_I: case ROP_CMP_F: case ROP_CMP_P:
				case ROP_GET_SLOT_I: case ROP_GET_SLOT_F: case ROP_GET_SLOT_O:
				case ROP_SET_SLOT_I: case ROP_SET_SLOT_F: case ROP_SET_SLOT_O:
				case ROP_BOX_I: case ROP_BOX_F: case ROP_BOX_O:
					break;
				default:
					lastGasPc = -1;
					break;
			}
		}
	}

	int coldTermPc = opCount;
	for (int pc = 0; pc < opCount; pc++) {
		if (code[pc * 4 + 0] == ROP_LABEL && code[pc * 4 + 3] == -1) {
			coldTermPc = pc;
			break;
		}
	}

	int *freqI = nI > 0 ? (int*)calloc((size_t)nI, sizeof(int)) : NULL;
	int *freqF = nF > 0 ? (int*)calloc((size_t)nF, sizeof(int)) : NULL;
	int *loopDepth = (int*)calloc((size_t)(opCount + 2), sizeof(int));
	for (int pc = 0; pc < coldTermPc; pc++) {
		int op = code[pc * 4 + 0];
		int tgt = -1;
		if (op == ROP_JMP || op == ROP_JNZ_I || op == ROP_JZ_I) tgt = code[pc * 4 + 2];
		else if (op == ROP_JCC_I || op == ROP_JCC_F || op == ROP_JCC_P) tgt = code[pc * 4 + 3] & 0x00FFFFFF;
		if (tgt >= 0 && tgt <= pc) {
			loopDepth[tgt]++;
			loopDepth[pc + 1]--;
		}
	}
	int curLoop = 0;
	int cCallWeight = 0;
	for (int pc = 0; pc < coldTermPc; pc++) {
		curLoop += loopDepth[pc];
		int w = (curLoop > 0) ? 16 : 1;
		int op  = code[pc * 4 + 0];
		int dst = code[pc * 4 + 1];
		int a   = code[pc * 4 + 2];
		int bc  = code[pc * 4 + 3];
		switch (op) {
			case ROP_MATH_UNARY_F: case ROP_MATH_BINARY_F:
			case ROP_FRAME_GET:
			case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE:
			case ROP_UNBOX_U: case ROP_UNBOX_O:
			case ROP_COERCE_S: case ROP_CONVERT_S:
			case ROP_PROP_SET_V:
			case ROP_NEW_REC: case ROP_NEW_ARR:
			case ROP_DYN_CMP: case ROP_STR_EQ: case ROP_TYPEOF_S:
			case ROP_IS_TYPE: case ROP_AS_TYPE: case ROP_COERCE_TYPE:
			case ROP_CALL_DYN:
				cCallWeight += w;
				break;
			case ROP_SET_SLOT_V: {
				int st = (bc >> 28) & 0xF;
				if (st != AVM2_TYPE_INT && st != AVM2_TYPE_NUMBER && st != AVM2_TYPE_BOOL)
					cCallWeight += w;
				break;
			}
			default:
				break;
		}
		#define BUMP_I(r) do { if (freqI && (r) >= 0 && (r) < nI && !(onlyConstDef && onlyConstDef[(r)])) freqI[(r)] += w; } while(0)
		#define BUMP_F(r) do { if (freqF && (r) >= 0 && (r) < nF) freqF[(r)] += w; } while(0)
		switch (op) {
			case ROP_CONST_I: case ROP_GET_SLOT_I: case ROP_GET_OBJ_SLOT_I: case ROP_VEC_LEN:
				BUMP_I(dst); break;
			case ROP_MOV_I: case ROP_NEG_I: case ROP_BITNOT_I: case ROP_NOT_B:
			case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
			case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
			case ROP_VEC_GET_I: case ROP_ARR_GET_I:
				BUMP_I(dst); BUMP_I(a); break;
			case ROP_INCR_I: case ROP_DECR_I: case ROP_JNZ_I: case ROP_JZ_I: case ROP_RET_I:
				BUMP_I(dst); break;
			case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I: case ROP_MOD_I:
			case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
			case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
				BUMP_I(dst); BUMP_I(a); BUMP_I(bc); break;
			case ROP_CMP_I:
				BUMP_I(dst); BUMP_I(a); BUMP_I(bc & 0x00FFFFFF); break;
			case ROP_JCC_I: case ROP_MOPS_SI8: case ROP_MOPS_SI16: case ROP_MOPS_SI32:
			case ROP_VEC_SET_I: case ROP_ARR_SET_I:
				BUMP_I(dst); BUMP_I(a); break;
			case ROP_SET_SLOT_I: case ROP_SET_OBJ_SLOT_I:
				BUMP_I(a); break;
			case ROP_I2F: case ROP_U2F: case ROP_MOPS_LF32: case ROP_MOPS_LF64:
			case ROP_VEC_GET_F:
				BUMP_F(dst); BUMP_I(a); break;
			case ROP_F2I:
				BUMP_I(dst); BUMP_F(a); break;
			case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
				BUMP_I(dst); BUMP_F(a); break;
			case ROP_CONST_F: case ROP_GET_SLOT_F: case ROP_GET_OBJ_SLOT_F:
				BUMP_F(dst); break;
			case ROP_MOV_F: case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
				BUMP_F(dst); BUMP_F(a); break;
			case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
			case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
				BUMP_F(dst); BUMP_F(a); BUMP_F(bc); break;
			case ROP_MATH_BINARY_F:
				BUMP_F(dst); BUMP_F(a); BUMP_F(bc & 0x00FFFFFF); break;
			case ROP_CMP_F:
				BUMP_I(dst); BUMP_F(a); BUMP_F(bc & 0x00FFFFFF); break;
			case ROP_JCC_F:
				BUMP_F(dst); BUMP_F(a); break;
			case ROP_SET_SLOT_F: case ROP_SET_OBJ_SLOT_F:
				BUMP_F(a); break;
			case ROP_RET_F:
				BUMP_F(dst); break;
			case ROP_BOX_I:
				BUMP_I(a); break;
			case ROP_BOX_F:
				BUMP_F(a); break;
			case ROP_UNBOX_I: case ROP_UNBOX_B: case ROP_PROP_GET_I:
			case ROP_DYN_EQ: case ROP_DYN_CMP: case ROP_STR_EQ: case ROP_IS_TYPE:
				BUMP_I(dst); break;
			case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_PROP_GET_F:
				BUMP_F(dst); break;
			case ROP_PROP_SET_I:
				BUMP_I(dst); break;
			case ROP_PROP_SET_F:
				BUMP_F(dst); break;
			case ROP_LATE_GET_IF: case ROP_LATE_SET_IF:
				BUMP_F(dst); BUMP_I(a & 0xFFFF); break;
			case ROP_LATE_GET_II: case ROP_LATE_SET_II:
				BUMP_I(dst); BUMP_I(a & 0xFFFF); break;
			default: break;
		}
		#undef BUMP_I
		#undef BUMP_F
	}
	free(onlyConstDef);

	int callerSaveThresh = 1 + 2 * cCallWeight;
	for (int k = 0; k < MAX_PIN_I && freqI != NULL; k++) {
		int bestR = -1;
		int bestV = (pm.numPinSavedI < MAX_PIN_SAVED_I) ? 1 : callerSaveThresh;
		for (int r = 0; r < nI; r++) {
			if (freqI[r] > bestV) { bestV = freqI[r]; bestR = r; }
		}
		if (bestR < 0) break;
		int idx = pm.numPinI++;
		pm.pinVRegI[idx] = bestR;
		if (pm.numPinSavedI < MAX_PIN_SAVED_I) {
			pm.pinHwI[idx] = SLJIT_S(3 + pm.numPinSavedI++);
		} else {
			pm.pinHwI[idx] = SLJIT_R(3 + pm.numPinScratchI++);
		}
		freqI[bestR] = -1;
	}
	for (int k = 0; k < MAX_PIN_F && freqF != NULL; k++) {
		int bestR = -1, bestV = callerSaveThresh;
		for (int r = 0; r < nF; r++) {
			if (freqF[r] > bestV) { bestV = freqF[r]; bestR = r; }
		}
		if (bestR < 0) break;
		pm.pinVRegF[pm.numPinF++] = bestR;
		freqF[bestR] = -1;
	}
	free(freqI);
	free(freqF);
	free(loopDepth);

	/* Identify virtual float regs whose ONLY definition in the method is a single ROP_CONST_F value */
	int *constPinIdxF = nF > 0 ? (int*)malloc((size_t)nF * sizeof(int)) : NULL;
	if (nF > 0 && constPinIdxF) {
		for (int f = 0; f < nF; f++) constPinIdxF[f] = -2; /* -2 = unseen, >=0 = unique constIdx, -1 = non-const/multi */
		int fpCursor = 0;
		for (int p = 0; p < meta->paramCount; p++) {
			if (meta->paramKinds[p] == 3) {
				if (fpCursor < nF) constPinIdxF[fpCursor] = -1;
				fpCursor++;
			}
		}
		for (int pc = 0; pc < opCount; pc++) {
			int op  = code[pc * 4 + 0];
			int dst = code[pc * 4 + 1];
			int a   = code[pc * 4 + 2];
			int bc  = code[pc * 4 + 3];
			#define READ_CF(r) do { int _f = (r); if (_f >= 0 && _f < nF && constPinIdxF[_f] == -2) constPinIdxF[_f] = -1; } while (0)
			#define KILL_CF(r) do { int _f = (r); if (_f >= 0 && _f < nF) constPinIdxF[_f] = -1; } while (0)
			switch (op) {
				case ROP_CONST_F:
					if (dst >= 0 && dst < nF) {
						if (a < 0 || a >= floatConstCount) constPinIdxF[dst] = -1;
						else if (constPinIdxF[dst] == -2) constPinIdxF[dst] = a;
						else if (constPinIdxF[dst] != a) constPinIdxF[dst] = -1;
					}
					break;
				case ROP_MOV_F: case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_UNARY_F:
					READ_CF(a); KILL_CF(dst); break;
				case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
				case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
					READ_CF(a); READ_CF(bc); KILL_CF(dst); break;
				case ROP_MATH_BINARY_F:
					READ_CF(a); READ_CF(bc & 0x00FFFFFF); KILL_CF(dst); break;
				case ROP_CMP_F:
					READ_CF(a); READ_CF(bc & 0x00FFFFFF); break;
				case ROP_JCC_F:
					READ_CF(dst); READ_CF(a); break;
				case ROP_F2I: case ROP_SET_SLOT_F: case ROP_SET_OBJ_SLOT_F:
				case ROP_MOPS_SF32: case ROP_MOPS_SF64: case ROP_VEC_SET_F:
				case ROP_BOX_F: case ROP_FRAME_CONST:
					READ_CF(a); break;
				case ROP_RET_F: case ROP_PROP_SET_F: case ROP_LATE_SET_IF:
					READ_CF(dst); break;
				case ROP_I2F: case ROP_U2F: case ROP_GET_SLOT_F: case ROP_GET_OBJ_SLOT_F:
				case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F:
				case ROP_UNBOX_F: case ROP_UNBOX_U: case ROP_PROP_GET_F: case ROP_LATE_GET_IF:
					KILL_CF(dst); break;
				case ROP_HOST_OP_F:
					READ_CF(bc & 0xFFFF); READ_CF((bc >> 16) & 0xFFFF); KILL_CF(dst); break;
				case ROP_CALL_SELF: case ROP_CALL_OBJ: case ROP_CALL_CLOSURE: case ROP_CALL_DYN:
					KILL_CF(dst); break;
				default:
					break;
			}
			#undef READ_CF
			#undef KILL_CF
		}
		for (int ci = 0; ci < 64 && ci < floatConstCount; ci++) {
			int cvr = splitConstVRegF[ci];
			if (cvr >= origNF && cvr < nF) constPinIdxF[cvr] = ci;
		}
	}
	pm.floatConsts = floatConsts;
	pm.floatConstCount = floatConstCount;
	pm.origNF = origNF;
	pm.totalNF = nF;
	pm.constPinIdxF = constPinIdxF;

	struct sljit_compiler *C = sljit_create_compiler(NULL);
	if (!C) { free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); return NULL; }

	/* Reserve local stack slot [0..7] for float<->bits or double const staging */
	sljit_s32 nIntScratch = 3 + pm.numPinScratchI; /* R0..R2 + R3..R5 */
	sljit_s32 nSaved = 3 + pm.numPinSavedI;        /* S0..S2 + S3.. */
	sljit_s32 nFloatScratch = 2 + pm.numPinF;      /* FR0..FR1 + FR2..FR12 */
	int leafVecV[2] = {-1, -1};
	int leafVecK[2] = {0, 0};
	int leafVecW[2] = {0, 0};
	if (meta->isWholeMethod && nV > 0 && g_swf_vec_hl_type != NULL && g_vec_fastkind_off >= 0) {
		int hasAnyCallLV = 0;
		for (int pc = 0; pc < opCount; pc++) {
			int op = code[pc * 4 + 0];
			if (op == ROP_CALL_SELF || op == ROP_CALL_OBJ || op == ROP_CALL_CLOSURE || op == ROP_CALL_DYN) {
				hasAnyCallLV = 1;
				break;
			}
		}
		if (!hasAnyCallLV) {
			int *vDefs = (int*)calloc((size_t)nV, sizeof(int));
			int *vReqK = (int*)calloc((size_t)nV, sizeof(int));
			int *vHasW = (int*)calloc((size_t)nV, sizeof(int));
			if (vDefs && vReqK && vHasW) {
				int vParamCnt = 0;
				for (int p = 0; p < meta->paramCount; p++)
					if (meta->paramKinds[p] == 13 || meta->paramKinds[p] == 0)
						vDefs[vParamCnt++] = 2;
				for (int pc = 0; pc < opCount; pc++) {
					int op  = code[pc * 4 + 0];
					int dst = code[pc * 4 + 1];
					int a   = code[pc * 4 + 2];
					switch (op) {
						case ROP_CONST_VAL: case ROP_MOV_V: case ROP_BOX_I: case ROP_BOX_F: case ROP_BOX_O:
						case ROP_COERCE_O: case ROP_GET_SLOT_V: case ROP_PROP_GET_V: case ROP_LATE_GET_V:
						case ROP_LEX_GET_V: case ROP_NEW_REC: case ROP_NEW_ARR: case ROP_DYN_ADD:
						case ROP_AS_TYPE: case ROP_COERCE_TYPE:
							if (dst >= 0 && dst < nV) vDefs[dst]++;
							break;
						case ROP_LATE_GET_IF: case ROP_LATE_SET_IF: {
							int rv = (a >> 16) & 0xFFFF;
							if (rv >= 0 && rv < nV) {
								vReqK[rv] = (vReqK[rv] == 0 || vReqK[rv] == 2) ? 2 : -1;
								if (op == ROP_LATE_SET_IF) vHasW[rv] = 1;
							}
							break;
						}
						case ROP_LATE_GET_II: case ROP_LATE_SET_II: {
							int rv = (a >> 16) & 0xFFFF;
							if (rv >= 0 && rv < nV) {
								vReqK[rv] = (vReqK[rv] == 0 || vReqK[rv] == 1) ? 1 : -1;
								if (op == ROP_LATE_SET_II) vHasW[rv] = 1;
							}
							break;
						}
						default:
							break;
					}
				}
				int nSlot = 0;
				for (int v = 0; v < nV && nSlot < 2; v++) {
					if (vDefs[v] == 1 && (vReqK[v] == 1 || vReqK[v] == 2)) {
						leafVecV[nSlot] = v;
						leafVecK[nSlot] = vReqK[v];
						leafVecW[nSlot] = vHasW[v];
						nSlot++;
					}
				}
			}
			free(vDefs); free(vReqK); free(vHasW);
		}
	}

	int leafObjP[2] = {-1, -1};
	int leafObjW[2] = {0, 0};
	if (!meta->isWholeMethod && nP > 0 && g_obj_jithdr_off > 0) {
		int hasAnyCallLO = 0;
		for (int pc = 0; pc < opCount; pc++) {
			int op = code[pc * 4 + 0];
			if (op == ROP_CALL_SELF || op == ROP_CALL_OBJ || op == ROP_CALL_CLOSURE || op == ROP_CALL_DYN || op == ROP_HOST_OP_F) {
				hasAnyCallLO = 1;
				break;
			}
		}
		if (!hasAnyCallLO) {
			int *pDefs = (int*)calloc((size_t)nP, sizeof(int));
			int *pNonEntry = (int*)calloc((size_t)nP, sizeof(int));
			int *pTouch = (int*)calloc((size_t)nP, sizeof(int));
			int *pHasW = (int*)calloc((size_t)nP, sizeof(int));
			if (pDefs && pNonEntry && pTouch && pHasW) {
				int pParamCnt = 0;
				for (int p = 0; p < meta->paramCount; p++)
					if (meta->paramKinds[p] == 12 && pParamCnt < nP)
						pDefs[pParamCnt++] = 1;
				int inEntryBb = 1;
				for (int pc = 0; pc < opCount; pc++) {
					if (pc > 0 && isTarget[pc]) inEntryBb = 0;
					int op  = code[pc * 4 + 0];
					int dst = code[pc * 4 + 1];
					int a   = code[pc * 4 + 2];
					switch (op) {
						case ROP_LABEL:
							if (pc > 0) inEntryBb = 0;
							break;
						case ROP_JMP: case ROP_JNZ_I: case ROP_JZ_I:
						case ROP_JCC_I: case ROP_JCC_F: case ROP_JCC_P:
							inEntryBb = 0;
							break;
						case ROP_CONST_NULL: case ROP_MOV_P: case ROP_THIS_P:
						case ROP_GET_SLOT_O: case ROP_GET_OBJ_SLOT_O:
							if (dst >= 0 && dst < nP) {
								pDefs[dst]++;
								if (!inEntryBb) pNonEntry[dst] = 1;
							}
							break;
						case ROP_GET_OBJ_SLOT_I: case ROP_GET_OBJ_SLOT_F:
							if (a >= 0 && a < nP) pTouch[a]++;
							break;
						case ROP_SET_OBJ_SLOT_I: case ROP_SET_OBJ_SLOT_F:
							if (dst >= 0 && dst < nP) { pTouch[dst]++; pHasW[dst] = 1; }
							break;
						case ROP_CHECK_NONNULL_P:
							if (dst >= 0 && dst < nP) pTouch[dst]++;
							break;
						default:
							break;
					}
				}
				int nObjSlot = 0;
				for (int p = 0; p < nP && nObjSlot < 2; p++) {
					if (pDefs[p] == 1 && !pNonEntry[p] && pTouch[p] >= 2) {
						leafObjP[nObjSlot] = p;
						leafObjW[nObjSlot] = pHasW[p];
						nObjSlot++;
					}
				}
			}
			free(pDefs); free(pNonEntry); free(pTouch); free(pHasW);
		}
	}

	uint8_t *leafObjDom0 = NULL;
	uint8_t *leafObjDom1 = NULL;
	if (leafObjP[0] >= 0 && opCount > 0) {
		leafObjDom0 = (uint8_t*)calloc((size_t)opCount, 1);
		if (leafObjP[1] >= 0) leafObjDom1 = (uint8_t*)calloc((size_t)opCount, 1);
		for (int s = 0; s < 2; s++) {
			int targetP = leafObjP[s];
			uint8_t *domArr = (s == 0) ? leafObjDom0 : leafObjDom1;
			if (targetP < 0 || !domArr) continue;
			for (int pc0 = 1; pc0 < opCount; pc0++) {
				int op0 = code[pc0 * 4 + 0];
				int d0  = code[pc0 * 4 + 1];
				int a0  = code[pc0 * 4 + 2];
				int checksP = (op0 == ROP_CHECK_NONNULL_P && d0 == targetP)
					|| ((op0 == ROP_GET_OBJ_SLOT_I || op0 == ROP_GET_OBJ_SLOT_F) && a0 == targetP)
					|| ((op0 == ROP_SET_OBJ_SLOT_I || op0 == ROP_SET_OBJ_SLOT_F) && d0 == targetP);
				if (!checksP || domArr[pc0]) continue;
				int domEnd = opCount;
				int shrunk = 1;
				while (shrunk && domEnd > pc0 + 1) {
					shrunk = 0;
					for (int j = 0; j < opCount; j++) {
						if (j >= pc0 && j < domEnd) continue;
						int jop = code[j * 4 + 0];
						int jt = -1;
						if (jop == ROP_JMP || jop == ROP_JNZ_I || jop == ROP_JZ_I) jt = code[j * 4 + 2];
						else if (jop == ROP_JCC_I || jop == ROP_JCC_F || jop == ROP_JCC_P) jt = code[j * 4 + 3] & 0x00FFFFFF;
						if (jt > pc0 && jt < domEnd) { domEnd = jt; shrunk = 1; }
					}
				}
				for (int q = pc0 + 1; q < domEnd; q++) domArr[q] = 1;
			}
		}
	}

	sljit_emit_enter(C, 0, SLJIT_ARGS1(W, P), nIntScratch | SLJIT_ENTER_FLOAT(nFloatScratch), nSaved, 48);
	if (leafVecV[0] >= 0 || leafObjP[0] >= 0) sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), 16, SLJIT_IMM, 0);
	if (leafVecV[1] >= 0) sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), 24, SLJIT_IMM, 0);
	if (leafObjP[1] >= 0) sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), 32, SLJIT_IMM, 0);

	/* Load ctx->ri into S2, gas into S1, and preload pinned registers */
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_S2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RI);
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
	sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
	/* Pre-stage pinned single-def float constants into ctx->rf once in prologue so loops emit 0 instructions! */
	if (constPinIdxF != NULL && pm.numPinF > 0) {
		int anyConstPinF = 0;
		for (int pi = 0; pi < pm.numPinF; pi++) {
			int vf = pm.pinVRegF[pi];
			if (vf >= 0 && vf < nF && constPinIdxF[vf] >= 0) { anyConstPinF = 1; break; }
		}
		if (anyConstPinF) {
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RF);
			for (int pi = 0; pi < pm.numPinF; pi++) {
				int vf = pm.pinVRegF[pi];
				if (vf >= 0 && vf < nF && constPinIdxF[vf] >= 0) {
					const double *cfp = &floatConsts[constPinIdxF[vf]];
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)cfp);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), 0);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), (sljit_sw)vf * 8, SLJIT_FR0, 0);
				}
			}
		}
	}
	reload_pinned_ints(C, &pm);
	reload_pinned_floats(C, &pm);

	uint8_t *bbHasConst = nI > 0 ? (uint8_t*)calloc((size_t)nI, 1) : NULL;
	int32_t *bbConstVal = nI > 0 ? (int32_t*)calloc((size_t)nI, sizeof(int32_t)) : NULL;
	BbSlotCache bsc;
	bb_slot_clear(&bsc);

	struct sljit_label **pcLabels = (struct sljit_label**)calloc((size_t)(opCount + 1), sizeof(struct sljit_label*));
	JumpFix *fixes = (JumpFix*)malloc(sizeof(JumpFix) * (size_t)(opCount * 2 + 16));
	int numFixes = 0;

	struct sljit_jump **trapGasJmps   = (struct sljit_jump**)malloc(sizeof(void*) * (size_t)(opCount + 4));
	struct sljit_jump **trapMopsJmps  = (struct sljit_jump**)malloc(sizeof(void*) * (size_t)(opCount * 2 + 4));
	struct sljit_jump **trapVNullJmps = (struct sljit_jump**)malloc(sizeof(void*) * (size_t)(opCount + 4));
	struct sljit_jump **trapVOobJmps  = (struct sljit_jump**)malloc(sizeof(void*) * (size_t)(opCount * 2 + 4));
	struct sljit_jump **trapPropJmps  = (struct sljit_jump**)malloc(sizeof(void*) * (size_t)(opCount + 4));
	int nGasJ = 0, nMopsJ = 0, nVNullJ = 0, nVOobJ = 0, nPropJ = 0;

	for (int pc = 0; pc < opCount; pc++) {
		if (pc == 0 || isTarget[pc]) {
			if (bbHasConst) memset(bbHasConst, 0, (size_t)nI);
			bb_slot_clear(&bsc);
		}
		if (isTarget[pc]) {
			pcLabels[pc] = sljit_emit_label(C);
		}
		int op  = code[pc * 4 + 0];
		int dst = code[pc * 4 + 1];
		int a   = code[pc * 4 + 2];
		int bc  = code[pc * 4 + 3];

		switch (op) {
			case ROP_NOP:
				break;

			case ROP_LABEL:
				if (bc == -1) {
					trapGasJmps[nGasJ++] = sljit_emit_jump(C, SLJIT_JUMP);
				} else if (a > 0) {
					sljit_emit_op2(C, SLJIT_SUB32, SLJIT_S1, 0, SLJIT_S1, 0, SLJIT_IMM, a);
					struct sljit_jump *jg = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_S1, 0, SLJIT_IMM, 0);
					if (bc > 0) {
						fixes[numFixes].jmp = jg;
						fixes[numFixes].targetPc = bc;
						numFixes++;
					} else {
						trapGasJmps[nGasJ++] = jg;
					}
				}
				break;

			case ROP_GAS_CHARGE:
				if (a > 0) {
					sljit_emit_op2(C, SLJIT_SUB32, SLJIT_S1, 0, SLJIT_S1, 0, SLJIT_IMM, a);
				}
				break;

			case ROP_CONST_I: {
				int32_t cv = (a >= 0 && a < intConstCount) ? intConsts[a] : 0;
				if (!(pureBbImm && dst >= 0 && dst < nI && pureBbImm[dst])) {
					int hw = find_pin_i(&pm, dst);
					if (hw >= 0)
						sljit_emit_op1(C, SLJIT_MOV32, hw, 0, SLJIT_IMM, cv);
					else
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S2), (sljit_sw)dst * 4, SLJIT_IMM, cv);
				}
				if (bbHasConst && dst >= 0 && dst < nI) {
					bbHasConst[dst] = 1;
					bbConstVal[dst] = cv;
				}
				break;
			}

			case ROP_CONST_F: {
				int hwF = find_pin_f(&pm, dst);
				if (hwF >= 0 && constPinIdxF != NULL && dst >= 0 && dst < nF && constPinIdxF[dst] >= 0)
					break;
				const double *fp = (a >= 0 && a < floatConstCount) ? &floatConsts[a] : NULL;
				static const double zeroD = 0.0;
				if (!fp) fp = &zeroD;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)fp);
				if (hwF >= 0) {
					sljit_emit_fop1(C, SLJIT_MOV_F64, hwF, 0, SLJIT_MEM1(SLJIT_R0), 0);
				} else {
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), 0);
					store_vf(C, &pm, dst, SLJIT_FR0);
				}
				break;
			}

			case ROP_MOV_I:
				if (dst != a) {
					load_vi(C, &pm, SLJIT_R0, a);
					store_vi(C, &pm, dst, SLJIT_R0);
				}
				break;

			case ROP_MOV_F:
				if (dst != a) {
					load_vf(C, &pm, SLJIT_FR0, a);
					store_vf(C, &pm, dst, SLJIT_FR0);
				}
				break;

			case ROP_I2F: {
				int hwI = find_pin_i(&pm, a);
				int hwF = find_pin_f(&pm, dst);
				int dstF = hwF >= 0 ? hwF : SLJIT_FR0;
				if (hwI >= 0)
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, dstF, 0, hwI, 0);
				else
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, dstF, 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)a * 4);
				if (hwF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_U2F: {
				int hwI = find_pin_i(&pm, a);
				int hwF = find_pin_f(&pm, dst);
				int dstF = hwF >= 0 ? hwF : SLJIT_FR0;
				if (hwI >= 0)
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_U32, dstF, 0, hwI, 0);
				else
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_U32, dstF, 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)a * 4);
				if (hwF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_F2I: {
				load_vf(C, &pm, SLJIT_FR0, a);
				int hwDst = find_pin_i(&pm, dst);
				int outR = hwDst >= 0 ? hwDst : SLJIT_R0;
#if defined(SLJIT_CONFIG_X86) && SLJIT_CONFIG_X86
				/* On x86/x86_64, CVTTSD2SI returns 0x80000000 (Integer Indefinite) on NaN, +-Inf, and any out-of-int32 value! */
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, outR, 0, SLJIT_FR0, 0);
				struct sljit_jump *jSlowIndef = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), outR, 0, SLJIT_IMM, (sljit_sw)(int32_t)0x80000000u);
				if (hwDst < 0) store_vi(C, &pm, dst, SLJIT_R0);
				struct sljit_jump *jDone = sljit_emit_jump(C, SLJIT_JUMP);
				sljit_set_label(jSlowIndef, sljit_emit_label(C));
				spill_pinned_floats(C, &pm);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS1(32, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_as3_f2i));
				reload_pinned_floats(C, &pm);
				store_vi(C, &pm, dst, SLJIT_RETURN_REG);
				sljit_set_label(jDone, sljit_emit_label(C));
#else
				static const double kMinI32 = -2147483648.0;
				static const double kMaxI32 =  2147483647.0;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMinI32);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				struct sljit_jump *jSlow1 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_LESS, SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMaxI32);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				struct sljit_jump *jSlow2 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_GREATER, SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, outR, 0, SLJIT_FR0, 0);
				if (hwDst < 0) store_vi(C, &pm, dst, SLJIT_R0);
				struct sljit_jump *jDone = sljit_emit_jump(C, SLJIT_JUMP);
				struct sljit_label *lSlow = sljit_emit_label(C);
				sljit_set_label(jSlow1, lSlow);
				sljit_set_label(jSlow2, lSlow);
				spill_pinned_floats(C, &pm);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS1(32, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_as3_f2i));
				reload_pinned_floats(C, &pm);
				store_vi(C, &pm, dst, SLJIT_RETURN_REG);
				sljit_set_label(jDone, sljit_emit_label(C));
#endif
				break;
			}

			case ROP_ADD_I:
			case ROP_SUB_I:
			case ROP_MUL_I:
			case ROP_AND_I:
			case ROP_OR_I:
			case ROP_XOR_I:
			case ROP_SHL_I:
			case ROP_SHR_I:
			case ROP_USHR_I: {
				sljit_s32 sop = SLJIT_ADD32;
				switch (op) {
					case ROP_ADD_I:  sop = SLJIT_ADD32; break;
					case ROP_SUB_I:  sop = SLJIT_SUB32; break;
					case ROP_MUL_I:  sop = SLJIT_MUL32; break;
					case ROP_AND_I:  sop = SLJIT_AND32; break;
					case ROP_OR_I:   sop = SLJIT_OR32;  break;
					case ROP_XOR_I:  sop = SLJIT_XOR32; break;
					case ROP_SHL_I:  sop = SLJIT_MSHL32; break;
					case ROP_SHR_I:  sop = SLJIT_MASHR32; break;
					case ROP_USHR_I: sop = SLJIT_MLSHR32; break;
				}
				int useImm = (op != ROP_MUL_I && bbHasConst && bc >= 0 && bc < nI && bbHasConst[bc]) ? 1 : 0;
				int32_t immV = useImm ? bbConstVal[bc] : 0;
				int hwA = find_pin_i(&pm, a);
				int hwD = find_pin_i(&pm, dst);
				int rA = hwA >= 0 ? hwA : SLJIT_R0;
				int rD = hwD >= 0 ? hwD : SLJIT_R0;
				if (hwA < 0) load_vi(C, &pm, SLJIT_R0, a);
				if (useImm) {
					if (op == ROP_SHL_I || op == ROP_SHR_I || op == ROP_USHR_I) {
						sljit_sw sh = (sljit_sw)(immV & 31);
						sljit_s32 shOp = (op == ROP_SHL_I) ? SLJIT_SHL32 : ((op == ROP_SHR_I) ? SLJIT_ASHR32 : SLJIT_LSHR32);
						if (sh == 0) {
							if (rD != rA) sljit_emit_op1(C, SLJIT_MOV32, rD, 0, rA, 0);
						} else {
							sljit_emit_op2(C, shOp, rD, 0, rA, 0, SLJIT_IMM, sh);
						}
					} else {
						sljit_emit_op2(C, sop, rD, 0, rA, 0, SLJIT_IMM, (sljit_sw)immV);
					}
				} else {
					int hwB = find_pin_i(&pm, bc);
					int rB = hwB >= 0 ? hwB : SLJIT_R1;
					if (hwB < 0) load_vi(C, &pm, SLJIT_R1, bc);
					sljit_emit_op2(C, sop, rD, 0, rA, 0, rB, 0);
				}
				if (hwD < 0) store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_NEG_I: {
				int hwA = find_pin_i(&pm, a);
				int hwD = find_pin_i(&pm, dst);
				int rA = hwA >= 0 ? hwA : SLJIT_R0;
				int rD = hwD >= 0 ? hwD : SLJIT_R0;
				if (hwA < 0) load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2(C, SLJIT_SUB32, rD, 0, SLJIT_IMM, 0, rA, 0);
				if (hwD < 0) store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_INCR_I: {
				int hwD = find_pin_i(&pm, dst);
				if (hwD >= 0) {
					sljit_emit_op2(C, SLJIT_ADD32, hwD, 0, hwD, 0, SLJIT_IMM, 1);
				} else {
					load_vi(C, &pm, SLJIT_R0, dst);
					sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
					store_vi(C, &pm, dst, SLJIT_R0);
				}
				break;
			}

			case ROP_DECR_I: {
				int hwD = find_pin_i(&pm, dst);
				if (hwD >= 0) {
					sljit_emit_op2(C, SLJIT_SUB32, hwD, 0, hwD, 0, SLJIT_IMM, 1);
				} else {
					load_vi(C, &pm, SLJIT_R0, dst);
					sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
					store_vi(C, &pm, dst, SLJIT_R0);
				}
				break;
			}

			case ROP_BITNOT_I: {
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2(C, SLJIT_XOR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, -1);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_NOT_B: {
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2u(C, SLJIT_SUB32 | SLJIT_SET_Z, SLJIT_R0, 0, SLJIT_IMM, 0);
				sljit_emit_op_flags(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_EQUAL);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_SIGN1_I: {
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2(C, SLJIT_SHL32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 31);
				sljit_emit_op2(C, SLJIT_ASHR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 31);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_SIGN8_I: {
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2(C, SLJIT_SHL32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 24);
				sljit_emit_op2(C, SLJIT_ASHR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 24);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_SIGN16_I: {
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op2(C, SLJIT_SHL32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 16);
				sljit_emit_op2(C, SLJIT_ASHR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 16);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_ADD_F:
			case ROP_SUB_F:
			case ROP_MUL_F:
			case ROP_DIV_F: {
				sljit_s32 fop = SLJIT_ADD_F64;
				if (op == ROP_SUB_F) fop = SLJIT_SUB_F64;
				else if (op == ROP_MUL_F) fop = SLJIT_MUL_F64;
				else if (op == ROP_DIV_F) fop = SLJIT_DIV_F64;
				int hwA = find_pin_f(&pm, a);
				int hwB = find_pin_f(&pm, bc);
				int hwD = find_pin_f(&pm, dst);
				int fA = hwA >= 0 ? hwA : SLJIT_FR0;
				int fD = hwD >= 0 ? hwD : SLJIT_FR0;
				if (hwA < 0) load_vf(C, &pm, SLJIT_FR0, a);
				if (hwB < 0 && constPinIdxF != NULL && bc >= 0 && bc < nF && constPinIdxF[bc] >= 0 && constPinIdxF[bc] < floatConstCount) {
					const double *cfp = &floatConsts[constPinIdxF[bc]];
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)cfp);
					sljit_emit_fop2(C, fop, fD, 0, fA, 0, SLJIT_MEM1(SLJIT_R2), 0);
				} else {
					int fB = hwB >= 0 ? hwB : SLJIT_FR1;
					if (hwB < 0) load_vf(C, &pm, SLJIT_FR1, bc);
					sljit_emit_fop2(C, fop, fD, 0, fA, 0, fB, 0);
				}
				if (hwD < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_MOD_I: {
				if (bbHasConst && bc >= 0 && bc < nI && bbHasConst[bc]) {
					int32_t d = bbConstVal[bc];
					if (d == 0 || d == 1 || d == -1) {
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_IMM, 0);
						store_vi(C, &pm, dst, SLJIT_R1);
						break;
					}
					load_vi(C, &pm, SLJIT_R0, a);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_IMM, d);
					sljit_emit_op0(C, SLJIT_DIVMOD_S32);
					store_vi(C, &pm, dst, SLJIT_R1);
					break;
				}
				load_vi(C, &pm, SLJIT_R1, bc);
				sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R2, 0, SLJIT_R1, 0, SLJIT_IMM, 1);
				struct sljit_jump *jZeroModI = sljit_emit_cmp(C, (SLJIT_LESS_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, 1);
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op0(C, SLJIT_DIVMOD_S32);
				struct sljit_jump *jDoneModI = sljit_emit_jump(C, SLJIT_JUMP);
				sljit_set_label(jZeroModI, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_set_label(jDoneModI, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R1);
				break;
			}

			case ROP_MOD_F: {
				/* Inline SLJIT int32 modulo fast-path (preserves IEEE-754 -0.0 & NaN, zero C calls & zero XMM spills!) */
				static const double kNegZeroMod = -0.0;
				struct sljit_jump *jColdModF[4];
				load_vf(C, &pm, SLJIT_FR1, bc);
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R1, 0, SLJIT_FR1, 0);
				sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R2, 0, SLJIT_R1, 0, SLJIT_IMM, 1);
				jColdModF[0] = sljit_emit_cmp(C, (SLJIT_LESS_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, 1);
				sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
				jColdModF[1] = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_NOT_EQUAL, SLJIT_FR0, 0, SLJIT_FR1, 0);

				load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R0, 0, SLJIT_FR0, 0);
				jColdModF[2] = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
				sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR1, 0, SLJIT_R0, 0);
				jColdModF[3] = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_NOT_EQUAL, SLJIT_FR0, 0, SLJIT_FR1, 0);

				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_R0, 0);
				sljit_emit_op0(C, SLJIT_DIVMOD_S32);
				struct sljit_jump *jNonZeroRem = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				struct sljit_jump *jPosZeroRem = sljit_emit_cmp(C, (SLJIT_SIG_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kNegZeroMod);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), 0);
				store_vf(C, &pm, dst, SLJIT_FR0);
				struct sljit_jump *jDoneNegZ = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lConvRem = sljit_emit_label(C);
				sljit_set_label(jNonZeroRem, lConvRem);
				sljit_set_label(jPosZeroRem, lConvRem);
				int hwModD = find_pin_f(&pm, dst);
				if (hwModD >= 0) {
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, hwModD, 0, SLJIT_R1, 0);
				} else {
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
					store_vf(C, &pm, dst, SLJIT_FR0);
				}
				struct sljit_jump *jDoneFastMod = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lColdMod = sljit_emit_label(C);
				for (int mi = 0; mi < 4; mi++) sljit_set_label(jColdModF[mi], lColdMod);
				load_vf(C, &pm, SLJIT_FR0, a);
				load_vf(C, &pm, SLJIT_FR1, bc);
				spill_pinned_floats(C, &pm);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(F64, F64, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_fmod));
				reload_pinned_floats(C, &pm);
				store_vf(C, &pm, dst, SLJIT_FR0);

				struct sljit_label *lDoneModF = sljit_emit_label(C);
				sljit_set_label(jDoneNegZ, lDoneModF);
				sljit_set_label(jDoneFastMod, lDoneModF);
				break;
			}

			case ROP_NEG_F: {
				int hwA = find_pin_f(&pm, a);
				int hwD = find_pin_f(&pm, dst);
				int fA = hwA >= 0 ? hwA : SLJIT_FR0;
				int fD = hwD >= 0 ? hwD : SLJIT_FR0;
				if (hwA < 0) load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_fop1(C, SLJIT_NEG_F64, fD, 0, fA, 0);
				if (hwD < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_MATH_ABS_F: {
				int hwA = find_pin_f(&pm, a);
				int hwD = find_pin_f(&pm, dst);
				int fA = hwA >= 0 ? hwA : SLJIT_FR0;
				int fD = hwD >= 0 ? hwD : SLJIT_FR0;
				if (hwA < 0) load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_fop1(C, SLJIT_ABS_F64, fD, 0, fA, 0);
				if (hwD < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_MATH_MIN_F:
			case ROP_MATH_MAX_F: {
				load_vf(C, &pm, SLJIT_FR0, a);
				load_vf(C, &pm, SLJIT_FR1, bc);
				/* If FR0 is NaN, keep FR0 (NaN); else if FR1 is NaN or FR1 < FR0 (or > FR0), pick FR1 */
				struct sljit_jump *jNanA = sljit_emit_fcmp(C, SLJIT_UNORDERED, SLJIT_FR0, 0, SLJIT_FR0, 0);
				sljit_s32 cmpKind = (op == ROP_MATH_MIN_F) ? (SLJIT_ORDERED_LESS) : (SLJIT_ORDERED_GREATER);
				struct sljit_jump *jKeepA = sljit_emit_fcmp(C, cmpKind, SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_FR1, 0);
				struct sljit_label *lDone = sljit_emit_label(C);
				sljit_set_label(jNanA, lDone);
				sljit_set_label(jKeepA, lDone);
				store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_MATH_UNARY_F: {
				load_vf(C, &pm, SLJIT_FR0, a);
				/* Note: call passes R0 (code) and FR0 (x); spill pinned floats first */
				spill_pinned_floats(C, &pm);
				/* Reload FR0 in case `a` was a pinned float, or just load_vf into FR0 after spill! */
				load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R0, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(F64, W, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_math_unary));
				/* Save return FR0 to local stack [0] before reloading pinned floats so FR0 isn't clobbered if safe, FR0 isn't pinned! */
				reload_pinned_floats(C, &pm);
				store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_MATH_BINARY_F: {
				int fnId = (bc >> 24) & 0xFF;
				int rhsF = bc & 0x00FFFFFF;
				spill_pinned_floats(C, &pm);
				load_vf(C, &pm, SLJIT_FR0, a);
				load_vf(C, &pm, SLJIT_FR1, rhsF);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R0, 0, SLJIT_IMM, fnId);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS3(F64, W, F64, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_math_binary));
				reload_pinned_floats(C, &pm);
				store_vf(C, &pm, dst, SLJIT_FR0);
				break;
			}

			case ROP_FRAME_COPY:
			case ROP_FRAME_STRING:
			case ROP_FRAME_CONST: {
				/* Re-read the arena after every possible callback. An inner method
				 * can grow all three backing arrays while this frame is suspended. */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_DOM_DATA);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), 24);
				sljit_emit_op2(C, SLJIT_SHL, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, 2);
				sljit_emit_op2(C, SLJIT_ADD, SLJIT_R2, 0, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), dst * 4,
					op == ROP_FRAME_COPY ? SLJIT_MEM1(SLJIT_R2) : SLJIT_IMM, op == ROP_FRAME_COPY ? a * 4 : bc);
				if (sizeof(void*) == 8)
					sljit_emit_op2(C, SLJIT_SHL, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, 1);
				sljit_emit_op2(C, SLJIT_ADD, SLJIT_R2, 0, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_OBJS);
				if (op == ROP_FRAME_STRING) {
					/* The body owns the immutable HL string array. Never embed a GC pointer. */
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VEC0_PTR);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_OBJS);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), dst * sizeof(void*), SLJIT_MEM1(SLJIT_R0), a * sizeof(void*));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_DOM_DATA);
					sljit_emit_fset64(C, SLJIT_FR0, 0.0);
				} else {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), dst * sizeof(void*),
						op == ROP_FRAME_COPY ? SLJIT_MEM1(SLJIT_R2) : SLJIT_IMM, op == ROP_FRAME_COPY ? a * sizeof(void*) : 0);
				}
				if (sizeof(void*) == 4)
					sljit_emit_op2(C, SLJIT_SHL, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, 1);
				if (op == ROP_FRAME_CONST)
					load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_op2(C, SLJIT_ADD, SLJIT_R2, 0, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
				if (op == ROP_FRAME_COPY)
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R2), a * 8);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), dst * 8, SLJIT_FR0, 0);
				break;
			}
			case ROP_FRAME_GET: {
				/* On a miss the following host span owns both the gas and the
				 * operation. A successful read skips exactly that one span. */
				struct sljit_jump *low = sljit_emit_cmp(C, SLJIT_SIG_LESS_EQUAL | SLJIT_32, SLJIT_S1, 0, SLJIT_IMM, 0);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, dst);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS3(W, P, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_frame_get));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				reload_pinned_floats(C, &pm);
				struct sljit_jump *miss = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_S1, 0, SLJIT_S1, 0, SLJIT_IMM, 1);
				fixes[numFixes].jmp = sljit_emit_jump(C, SLJIT_JUMP);
				fixes[numFixes++].targetPc = bc;
				struct sljit_label *slow = sljit_emit_label(C);
				sljit_set_label(low, slow);
				sljit_set_label(miss, slow);
				break;
			}
			case ROP_HOST_OP_F: {
				int arg0Reg = bc & 0xFFFF;
				int arg1Reg = (bc >> 16) & 0xFFFF;
				/* Sync gas to vmState[0] before host callback */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				spill_pinned_floats(C, &pm);
				load_vf(C, &pm, SLJIT_FR0, arg0Reg);
				load_vf(C, &pm, SLJIT_FR1, arg1Reg);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (sljit_sw)(uint32_t)a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(F64, P, W, F64, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_host_op));
				reload_pinned_floats(C, &pm);
				store_vf(C, &pm, dst, SLJIT_FR0);
				/* Reload gas & check trap vmState[8] */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), 8);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				break;
			}

			case ROP_CMP_I: {
				int rhs = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				int hwA = find_pin_i(&pm, a);
				int rA = hwA >= 0 ? hwA : SLJIT_R0;
				if (hwA < 0) load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 1);
				struct sljit_jump *jTrue;
				if (bbHasConst && rhs >= 0 && rhs < nI && bbHasConst[rhs]) {
					jTrue = sljit_emit_cmp(C, map_int_cc(cc) | SLJIT_32, rA, 0, SLJIT_IMM, (sljit_sw)bbConstVal[rhs]);
				} else {
					int hwR = find_pin_i(&pm, rhs);
					int rR = hwR >= 0 ? hwR : SLJIT_R1;
					if (hwR < 0) load_vi(C, &pm, SLJIT_R1, rhs);
					jTrue = sljit_emit_cmp(C, map_int_cc(cc) | SLJIT_32, rA, 0, rR, 0);
				}
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 0);
				sljit_set_label(jTrue, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R2);
				break;
			}

			case ROP_CMP_F: {
				int rhs = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				load_vf(C, &pm, SLJIT_FR0, a);
				load_vf(C, &pm, SLJIT_FR1, rhs);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 1);
				struct sljit_jump *jTrue = sljit_emit_fcmp(C, map_float_cc(cc), SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 0);
				sljit_set_label(jTrue, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R2);
				break;
			}

			case ROP_GET_SLOT_I: {
				int cachedVi = bb_find_this_slot(&bsc, a, 1);
				if (cachedVi >= 0) {
					if (cachedVi != dst) {
						load_vi(C, &pm, SLJIT_R0, cachedVi);
						store_vi(C, &pm, dst, SLJIT_R0);
					}
					bb_invalidate_vi(&bsc, dst);
					if (cachedVi == dst) bb_record_this_slot(&bsc, a, 1, dst);
				} else {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					int hwD = find_pin_i(&pm, dst);
					int rD = hwD >= 0 ? hwD : SLJIT_R1;
					sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, rD, 0, SLJIT_FR0, 0);
					if (hwD < 0) store_vi(C, &pm, dst, SLJIT_R1);
					bb_invalidate_vi(&bsc, dst);
					bb_record_this_slot(&bsc, a, 1, dst);
				}
				break;
			}

			case ROP_GET_SLOT_F: {
				int cachedVf = bb_find_this_slot(&bsc, a, 2);
				if (cachedVf >= 0) {
					if (cachedVf != dst) {
						load_vf(C, &pm, SLJIT_FR0, cachedVf);
						store_vf(C, &pm, dst, SLJIT_FR0);
					}
					bb_invalidate_vf(&bsc, dst);
					if (cachedVf == dst) bb_record_this_slot(&bsc, a, 2, dst);
				} else {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
					int hwF = find_pin_f(&pm, dst);
					int fD = hwF >= 0 ? hwF : SLJIT_FR0;
					sljit_emit_fop1(C, SLJIT_MOV_F64, fD, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					if (hwF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
					bb_invalidate_vf(&bsc, dst);
					bb_record_this_slot(&bsc, a, 2, dst);
				}
				break;
			}

			case ROP_SET_SLOT_I: {
				int hwA = find_pin_i(&pm, a);
				if (hwA >= 0)
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, hwA, 0);
				else
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)a * 4);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, bc);
				bb_invalidate_obj_slot_aliased(&bsc, -1, dst);
				bb_record_this_slot(&bsc, dst, 1, a);
				break;
			}

			case ROP_SET_SLOT_F: {
				load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, 5 /* TAG_FLOAT */);
				bb_invalidate_obj_slot_aliased(&bsc, -1, dst);
				bb_record_this_slot(&bsc, dst, 2, a);
				break;
			}

			case ROP_MOPS_LI8:
			case ROP_MOPS_LI16:
			case ROP_MOPS_LI32:
			case ROP_MOPS_LF32:
			case ROP_MOPS_LF64: {
				int width = (op == ROP_MOPS_LI8) ? 1 : ((op == ROP_MOPS_LI16) ? 2 : ((op == ROP_MOPS_LF64) ? 8 : 4));
				load_vi(C, &pm, SLJIT_R0, a);
				trapMopsJmps[nMopsJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
				sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R1, 0, SLJIT_R0, 0, SLJIT_IMM, width);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), 12 /* domLen */);
				trapMopsJmps[nMopsJ++] = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_R2, 0);
				/* Sign/zero-extend 32-bit offset R0 to 64-bit word for pointer addition */
				sljit_emit_op1(C, SLJIT_MOV_S32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_DOM_DATA);
				sljit_emit_op2(C, SLJIT_ADD, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_R0, 0);
				if (op == ROP_MOPS_LI8) {
					sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					store_vi(C, &pm, dst, SLJIT_R0);
				} else if (op == ROP_MOPS_LI16) {
					sljit_emit_op1(C, SLJIT_MOV32_U16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					store_vi(C, &pm, dst, SLJIT_R0);
				} else if (op == ROP_MOPS_LI32) {
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					store_vi(C, &pm, dst, SLJIT_R0);
				} else if (op == ROP_MOPS_LF32) {
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_F32, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					store_vf(C, &pm, dst, SLJIT_FR0);
				} else {
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					store_vf(C, &pm, dst, SLJIT_FR0);
				}
				break;
			}

			case ROP_MOPS_SI8:
			case ROP_MOPS_SI16:
			case ROP_MOPS_SI32:
			case ROP_MOPS_SF32:
			case ROP_MOPS_SF64: {
				int width = (op == ROP_MOPS_SI8) ? 1 : ((op == ROP_MOPS_SI16) ? 2 : ((op == ROP_MOPS_SF64) ? 8 : 4));
				load_vi(C, &pm, SLJIT_R0, dst); /* addr */
				trapMopsJmps[nMopsJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
				sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R1, 0, SLJIT_R0, 0, SLJIT_IMM, width);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), 12 /* domLen */);
				trapMopsJmps[nMopsJ++] = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_R2, 0);
				sljit_emit_op1(C, SLJIT_MOV_S32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_DOM_DATA);
				sljit_emit_op2(C, SLJIT_ADD, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_R0, 0);
				if (op == ROP_MOPS_SI8) {
					load_vi(C, &pm, SLJIT_R0, a);
					sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_R0, 0);
				} else if (op == ROP_MOPS_SI16) {
					load_vi(C, &pm, SLJIT_R0, a);
					sljit_emit_op1(C, SLJIT_MOV32_U16, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_R0, 0);
				} else if (op == ROP_MOPS_SI32) {
					load_vi(C, &pm, SLJIT_R0, a);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_R0, 0);
				} else if (op == ROP_MOPS_SF32) {
					load_vf(C, &pm, SLJIT_FR0, a);
					sljit_emit_fop1(C, SLJIT_CONV_F32_FROM_F64, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_FR0, 0);
				} else {
					load_vf(C, &pm, SLJIT_FR0, a);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_FR0, 0);
				}
				break;
			}

			case ROP_VEC_LEN: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), a == 0 ? 24 : 28);
				trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_VEC_GET_I:
			case ROP_VEC_GET_F: {
				int which = bc;
				load_vi(C, &pm, SLJIT_R0, a); /* index */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R2), which == 0 ? 24 : 28);
				trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				trapVOobJmps[nVOobJ++]   = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_R1, 0); /* unsigned >= checks <0 and >=len in ONE branch! */
				sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), which == 0 ? OFF_CTX_VEC0_PTR : OFF_CTX_VEC1_PTR);
				if (op == ROP_VEC_GET_I) {
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 2);
					store_vi(C, &pm, dst, SLJIT_R0);
				} else {
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 3);
					store_vf(C, &pm, dst, SLJIT_FR0);
				}
				break;
			}

			case ROP_VEC_SET_I:
			case ROP_VEC_SET_F: {
				int which = bc;
				load_vi(C, &pm, SLJIT_R0, dst); /* index */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R2), which == 0 ? 24 : 28);
				trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				trapVOobJmps[nVOobJ++]   = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), which == 0 ? OFF_CTX_VEC0_PTR : OFF_CTX_VEC1_PTR);
				if (op == ROP_VEC_SET_I) {
					load_vi(C, &pm, SLJIT_R2, a);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 2, SLJIT_R2, 0);
				} else {
					load_vf(C, &pm, SLJIT_FR0, a);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 3, SLJIT_FR0, 0);
				}
				break;
			}

			case ROP_ARR_GET_I: {
				/* Dense AS3 Array<Int> read: OOB returns 0 (int(undefined) == 0), null traps #1009 */
				int which = bc;
				load_vi(C, &pm, SLJIT_R0, a); /* index */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R2), which == 0 ? 24 : 28);
				trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 0);
				struct sljit_jump *jOob = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), which == 0 ? OFF_CTX_VEC0_PTR : OFF_CTX_VEC1_PTR);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 2);
				sljit_set_label(jOob, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R2);
				break;
			}

			case ROP_ARR_SET_I: {
				/* Dense AS3 Array<Int> write: in-bounds fast raw store; OOB delegates to hostCall grow */
				int which = bc;
				load_vi(C, &pm, SLJIT_R0, dst); /* index */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R2), which == 0 ? 24 : 28);
				trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);
				struct sljit_jump *jGrow = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), which == 0 ? OFF_CTX_VEC0_PTR : OFF_CTX_VEC1_PTR);
				load_vi(C, &pm, SLJIT_R2, a);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 2, SLJIT_R2, 0);
				struct sljit_jump *jArrDone = sljit_emit_jump(C, SLJIT_JUMP);

				sljit_set_label(jGrow, sljit_emit_label(C));
				/* Call hostCall(hop=20 + which, 0, (double)idx, (double)val) to grow/deopt cleanly */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 0, SLJIT_S1, 0);
				spill_pinned_floats(C, &pm);
				load_vi(C, &pm, SLJIT_R0, dst);
				sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R0, 0);
				load_vi(C, &pm, SLJIT_R0, a);
				sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR1, 0, SLJIT_R0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, 20 + which);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(F64, P, W, F64, F64), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_host_op));
				reload_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), 8);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 0);

				sljit_set_label(jArrDone, sljit_emit_label(C));
				break;
			}

			case ROP_JMP: {
				fixes[numFixes].jmp = sljit_emit_jump(C, SLJIT_JUMP);
				fixes[numFixes].targetPc = a;
				numFixes++;
				break;
			}

			case ROP_JNZ_I: {
				int hwD = find_pin_i(&pm, dst);
				int rD = hwD >= 0 ? hwD : SLJIT_R0;
				if (hwD < 0) load_vi(C, &pm, SLJIT_R0, dst);
				fixes[numFixes].jmp = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), rD, 0, SLJIT_IMM, 0);
				fixes[numFixes].targetPc = a;
				numFixes++;
				break;
			}

			case ROP_JZ_I: {
				int hwD = find_pin_i(&pm, dst);
				int rD = hwD >= 0 ? hwD : SLJIT_R0;
				if (hwD < 0) load_vi(C, &pm, SLJIT_R0, dst);
				fixes[numFixes].jmp = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), rD, 0, SLJIT_IMM, 0);
				fixes[numFixes].targetPc = a;
				numFixes++;
				break;
			}

			case ROP_JCC_I: {
				int tgt = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				int hwL = find_pin_i(&pm, dst);
				int rL = hwL >= 0 ? hwL : SLJIT_R0;
				if (hwL < 0) load_vi(C, &pm, SLJIT_R0, dst);
				if (bbHasConst && a >= 0 && a < nI && bbHasConst[a]) {
					fixes[numFixes].jmp = sljit_emit_cmp(C, map_int_cc(cc) | SLJIT_32, rL, 0, SLJIT_IMM, (sljit_sw)bbConstVal[a]);
				} else {
					int hwR = find_pin_i(&pm, a);
					int rR = hwR >= 0 ? hwR : SLJIT_R1;
					if (hwR < 0) load_vi(C, &pm, SLJIT_R1, a);
					fixes[numFixes].jmp = sljit_emit_cmp(C, map_int_cc(cc) | SLJIT_32, rL, 0, rR, 0);
				}
				fixes[numFixes].targetPc = tgt;
				numFixes++;
				break;
			}

			case ROP_JCC_F: {
				int tgt = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				int hwL = find_pin_f(&pm, dst);
				int hwR = find_pin_f(&pm, a);
				int fL = hwL >= 0 ? hwL : SLJIT_FR0;
				if (hwL < 0) load_vf(C, &pm, SLJIT_FR0, dst);
				if (hwR < 0 && constPinIdxF != NULL && a >= 0 && a < nF && constPinIdxF[a] >= 0 && constPinIdxF[a] < floatConstCount) {
					const double *cfp = &floatConsts[constPinIdxF[a]];
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)cfp);
					fixes[numFixes].jmp = sljit_emit_fcmp(C, map_float_cc(cc), fL, 0, SLJIT_MEM1(SLJIT_R2), 0);
				} else {
					int fR = hwR >= 0 ? hwR : SLJIT_FR1;
					if (hwR < 0) load_vf(C, &pm, SLJIT_FR1, a);
					fixes[numFixes].jmp = sljit_emit_fcmp(C, map_float_cc(cc), fL, 0, fR, 0);
				}
				fixes[numFixes].targetPc = tgt;
				numFixes++;
				break;
			}

			case ROP_CALL_SELF: {
				sljit_sw packed = (((sljit_sw)methodId & 0xFFFF) << 32) | (((sljit_sw)a & 0xFFFF) << 16) | ((sljit_sw)bc & 0xFFFF);
				/* Flush pinned ints, floats, and gas before calling helper_call_self */
				spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);

				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, packed);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, dst);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS3(W, P, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_call_self));

				/* Reload gas & pinned regs, check trap return in R0 */
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_ints(C, &pm);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_RET_VOID: {
				static const double zeroRet = 0.0;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&zeroRet);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), 0);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), 16, SLJIT_FR0, 0);
				sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);
				break;
			}

			case ROP_RET_I: {
				load_vi(C, &pm, SLJIT_R1, dst);
				sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), 16, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 36, SLJIT_R1, 0);
				sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);
				break;
			}

			case ROP_RET_F: {
				load_vf(C, &pm, SLJIT_FR0, dst);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), 16, SLJIT_FR0, 0);
				sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);
				break;
			}

			case ROP_CONST_NULL: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, 0);
				store_vp(C, dst, SLJIT_R0);
				break;
			}

			case ROP_MOV_P: {
				if (dst != a) {
					load_vp(C, SLJIT_R0, a);
					store_vp(C, dst, SLJIT_R0);
				}
				break;
			}

			case ROP_THIS_P: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
				store_vp(C, dst, SLJIT_R0);
				break;
			}

			case ROP_GET_SLOT_O: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, 0);
				struct sljit_jump *jNotObj = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 6);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_OBJS);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * (sljit_sw)sizeof(void*));
				sljit_set_label(jNotObj, sljit_emit_label(C));
				store_vp(C, dst, SLJIT_R1);
				break;
			}

			case ROP_SET_SLOT_O: {
				load_vp(C, SLJIT_R1, a);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_OBJS);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 6);
				struct sljit_jump *jNonNull = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 1);
				sljit_set_label(jNonNull, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_R2, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_WROTE_OBJ_SLOT, SLJIT_IMM, 1);
				bb_invalidate_this_slot(&bsc, dst);
				bb_invalidate_obj_slot_aliased(&bsc, -1, dst);
				break;
			}

			case ROP_CHECK_NONNULL_P: {
				int cSlot = (dst == leafObjP[0]) ? 0 : ((dst == leafObjP[1]) ? 1 : -1);
				if (cSlot >= 0) {
					int isDom = (cSlot == 0 ? (leafObjDom0 && leafObjDom0[pc]) : (leafObjDom1 && leafObjDom1[pc]));
					if (!isDom && !(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
						sljit_sw spNums = cSlot == 0 ? 16 : 32;
						sljit_sw spTags = cSlot == 0 ? 24 : 40;
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_SP), spNums);
						struct sljit_jump *jHit = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						load_vp(C, SLJIT_R0, dst);
						trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
						if (leafObjW[cSlot]) {
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spTags, SLJIT_R1, 0);
						}
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spNums, SLJIT_R0, 0);
						sljit_set_label(jHit, sljit_emit_label(C));
					}
					if (dst >= 0 && dst < BB_PTR_CAP) {
						bsc.ptrNonNull[dst] = 1;
						if (leafObjW[cSlot]) bsc.ptrDirty[dst] = 1;
					}
				} else if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
					load_vp(C, SLJIT_R0, dst);
					trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
					if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrNonNull[dst] = 1;
				}
				break;
			}

			case ROP_GET_OBJ_SLOT_I: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				int cachedVi = bb_find_obj_slot(&bsc, a, slotId, 1);
				if (cachedVi >= 0) {
					if (cachedVi != dst) {
						load_vi(C, &pm, SLJIT_R0, cachedVi);
						store_vi(C, &pm, dst, SLJIT_R0);
					}
					bb_invalidate_vi(&bsc, dst);
					if (cachedVi == dst) bb_record_obj_slot(&bsc, a, slotId, 1, dst);
				} else {
					int cSlot = (a == leafObjP[0]) ? 0 : ((a == leafObjP[1]) ? 1 : -1);
					if (cSlot >= 0) {
						sljit_sw spNums = cSlot == 0 ? 16 : 32;
						sljit_sw spTags = cSlot == 0 ? 24 : 40;
						int isDom = (cSlot == 0 ? (leafObjDom0 && leafObjDom0[pc]) : (leafObjDom1 && leafObjDom1[pc]));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_SP), spNums);
						if (!isDom && !(a >= 0 && a < BB_PTR_CAP && bsc.ptrNonNull[a])) {
							struct sljit_jump *jHit = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							load_vp(C, SLJIT_R0, a);
							trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
							if (leafObjW[cSlot]) {
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spTags, SLJIT_R1, 0);
							}
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spNums, SLJIT_R0, 0);
							sljit_set_label(jHit, sljit_emit_label(C));
						}
						if (a >= 0 && a < BB_PTR_CAP) {
							bsc.ptrNonNull[a] = 1;
							if (leafObjW[cSlot]) bsc.ptrDirty[a] = 1;
						}
					} else {
						load_vp(C, SLJIT_R0, a);
						if (!(a >= 0 && a < BB_PTR_CAP && bsc.ptrNonNull[a])) {
							trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							if (a >= 0 && a < BB_PTR_CAP) bsc.ptrNonNull[a] = 1;
						}
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
					}
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)slotId * 8);
					int hwD = find_pin_i(&pm, dst);
					int rD = hwD >= 0 ? hwD : SLJIT_R1;
					sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, rD, 0, SLJIT_FR0, 0);
					if (hwD < 0) store_vi(C, &pm, dst, SLJIT_R1);
					bb_invalidate_vi(&bsc, dst);
					bb_record_obj_slot(&bsc, a, slotId, 1, dst);
				}
				break;
			}

			case ROP_GET_OBJ_SLOT_F: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				int cachedVf = bb_find_obj_slot(&bsc, a, slotId, 2);
				if (cachedVf >= 0) {
					if (cachedVf != dst) {
						load_vf(C, &pm, SLJIT_FR0, cachedVf);
						store_vf(C, &pm, dst, SLJIT_FR0);
					}
					bb_invalidate_vf(&bsc, dst);
					if (cachedVf == dst) bb_record_obj_slot(&bsc, a, slotId, 2, dst);
				} else {
					int cSlot = (a == leafObjP[0]) ? 0 : ((a == leafObjP[1]) ? 1 : -1);
					if (cSlot >= 0) {
						sljit_sw spNums = cSlot == 0 ? 16 : 32;
						sljit_sw spTags = cSlot == 0 ? 24 : 40;
						int isDom = (cSlot == 0 ? (leafObjDom0 && leafObjDom0[pc]) : (leafObjDom1 && leafObjDom1[pc]));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_SP), spNums);
						if (!isDom && !(a >= 0 && a < BB_PTR_CAP && bsc.ptrNonNull[a])) {
							struct sljit_jump *jHit = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							load_vp(C, SLJIT_R0, a);
							trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
							if (leafObjW[cSlot]) {
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spTags, SLJIT_R1, 0);
							}
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spNums, SLJIT_R0, 0);
							sljit_set_label(jHit, sljit_emit_label(C));
						}
						if (a >= 0 && a < BB_PTR_CAP) {
							bsc.ptrNonNull[a] = 1;
							if (leafObjW[cSlot]) bsc.ptrDirty[a] = 1;
						}
					} else {
						load_vp(C, SLJIT_R0, a);
						if (!(a >= 0 && a < BB_PTR_CAP && bsc.ptrNonNull[a])) {
							trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							if (a >= 0 && a < BB_PTR_CAP) bsc.ptrNonNull[a] = 1;
						}
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
					}
					int hwF = find_pin_f(&pm, dst);
					int fD = hwF >= 0 ? hwF : SLJIT_FR0;
					sljit_emit_fop1(C, SLJIT_MOV_F64, fD, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)slotId * 8);
					if (hwF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
					bb_invalidate_vf(&bsc, dst);
					bb_record_obj_slot(&bsc, a, slotId, 2, dst);
				}
				break;
			}

			case ROP_GET_OBJ_SLOT_O: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				load_vp(C, SLJIT_R0, a);
				if (!(a >= 0 && a < BB_PTR_CAP && bsc.ptrNonNull[a])) {
					trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
					if (a >= 0 && a < BB_PTR_CAP) bsc.ptrNonNull[a] = 1;
				}
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, 0);
				struct sljit_jump *jNotObj2 = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 6);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_OBJS);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * (sljit_sw)sizeof(void*));
				sljit_set_label(jNotObj2, sljit_emit_label(C));
				store_vp(C, dst, SLJIT_R2);
				bb_invalidate_vp(&bsc, dst);
				break;
			}

			case ROP_SET_OBJ_SLOT_I: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				int wtag   = (bc >> 16) & 0xFF;
				int hwA = find_pin_i(&pm, a);
				if (hwA >= 0)
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, hwA, 0);
				else
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_S2), (sljit_sw)a * 4);
				int cSlot = (dst == leafObjP[0]) ? 0 : ((dst == leafObjP[1]) ? 1 : -1);
				if (cSlot >= 0) {
					sljit_sw spNums = cSlot == 0 ? 16 : 32;
					sljit_sw spTags = cSlot == 0 ? 24 : 40;
					int isDom = (cSlot == 0 ? (leafObjDom0 && leafObjDom0[pc]) : (leafObjDom1 && leafObjDom1[pc]));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_SP), spNums);
					if (!isDom && !(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
						struct sljit_jump *jHit = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						load_vp(C, SLJIT_R0, dst);
						trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spTags, SLJIT_R1, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spNums, SLJIT_R0, 0);
						sljit_set_label(jHit, sljit_emit_label(C));
					}
					if (dst >= 0 && dst < BB_PTR_CAP) { bsc.ptrNonNull[dst] = 1; bsc.ptrDirty[dst] = 1; }
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)slotId * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_SP), spTags);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4, SLJIT_IMM, wtag);
				} else {
					load_vp(C, SLJIT_R0, dst);
					if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
						trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrNonNull[dst] = 1;
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
					if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrDirty[dst])) {
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
						if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrDirty[dst] = 1;
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4, SLJIT_IMM, wtag);
				}
				bb_invalidate_this_slot(&bsc, slotId);
				bb_invalidate_obj_slot_aliased(&bsc, dst, slotId);
				bb_record_obj_slot(&bsc, dst, slotId, 1, a);
				break;
			}

			case ROP_SET_OBJ_SLOT_F: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				load_vf(C, &pm, SLJIT_FR0, a);
				int cSlot = (dst == leafObjP[0]) ? 0 : ((dst == leafObjP[1]) ? 1 : -1);
				if (cSlot >= 0) {
					sljit_sw spNums = cSlot == 0 ? 16 : 32;
					sljit_sw spTags = cSlot == 0 ? 24 : 40;
					int isDom = (cSlot == 0 ? (leafObjDom0 && leafObjDom0[pc]) : (leafObjDom1 && leafObjDom1[pc]));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_SP), spNums);
					if (!isDom && !(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
						struct sljit_jump *jHit = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						load_vp(C, SLJIT_R0, dst);
						trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spTags, SLJIT_R1, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spNums, SLJIT_R0, 0);
						sljit_set_label(jHit, sljit_emit_label(C));
					}
					if (dst >= 0 && dst < BB_PTR_CAP) { bsc.ptrNonNull[dst] = 1; bsc.ptrDirty[dst] = 1; }
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)slotId * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_SP), spTags);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4, SLJIT_IMM, 5);
				} else {
					load_vp(C, SLJIT_R0, dst);
					if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
						trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
						if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrNonNull[dst] = 1;
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
					if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrDirty[dst])) {
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
						if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrDirty[dst] = 1;
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_NUMS);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4, SLJIT_IMM, 5);
				}
				bb_invalidate_this_slot(&bsc, slotId);
				bb_invalidate_obj_slot_aliased(&bsc, dst, slotId);
				bb_record_obj_slot(&bsc, dst, slotId, 2, a);
				break;
			}

			case ROP_SET_OBJ_SLOT_O: {
				if (g_obj_jithdr_off <= 0) { sljit_free_compiler(C); free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes); free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps); return NULL; }
				int slotId = bc & 0xFFFF;
				load_vp(C, SLJIT_R1, a);
				load_vp(C, SLJIT_R0, dst);
				if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrNonNull[dst])) {
					trapVNullJmps[nVNullJ++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
					if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrNonNull[dst] = 1;
				}
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)g_obj_jithdr_off);
				if (!(dst >= 0 && dst < BB_PTR_CAP && bsc.ptrDirty[dst])) {
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), OFF_HDR_DIRTY_FLAG, SLJIT_IMM, 1);
					if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrDirty[dst] = 1;
				}
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_OBJS);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), (sljit_sw)slotId * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 6);
				struct sljit_jump *jNonNull2 = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 1);
				sljit_set_label(jNonNull2, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), OFF_HDR_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)slotId * 4, SLJIT_R2, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_WROTE_OBJ_SLOT, SLJIT_IMM, 1);
				bb_invalidate_this_slot(&bsc, slotId);
				bb_invalidate_obj_slot_aliased(&bsc, -1, slotId);
				break;
			}

			case ROP_CMP_P: {
				int rhs = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				load_vp(C, SLJIT_R0, a);
				load_vp(C, SLJIT_R1, rhs);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 1);
				struct sljit_jump *jTrueP = sljit_emit_cmp(C, cc == CC_NEQ ? SLJIT_NOT_EQUAL : SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, 0);
				sljit_set_label(jTrueP, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R2);
				break;
			}

			case ROP_JCC_P: {
				int tgt = bc & 0x00FFFFFF;
				int cc  = (bc >> 24) & 0xFF;
				load_vp(C, SLJIT_R0, dst);
				load_vp(C, SLJIT_R1, a);
				fixes[numFixes].jmp = sljit_emit_cmp(C, cc == CC_NEQ ? SLJIT_NOT_EQUAL : SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_R1, 0);
				fixes[numFixes].targetPc = tgt;
				numFixes++;
				break;
			}

			case ROP_CALL_OBJ: {
				int targetNameId = (bc >> 16) & 0xFFFF;
				int siteIdx      = bc & 0xFFFF;
				sljit_sw packed = (((sljit_sw)methodId & 0xFFFF) << 32) | (((sljit_sw)targetNameId & 0xFFFF) << 16) | ((sljit_sw)siteIdx & 0xFFFF);
				spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);

				load_vp(C, SLJIT_R1, a); /* targetObj */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, packed);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, dst);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, P, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_call_obj));

				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_ints(C, &pm);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_RET_O: {
				load_vp(C, SLJIT_R1, dst);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RET_OBJ, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);
				break;
			}

			case ROP_CALL_CLOSURE: {
				int dstKind = (bc >> 16) & 0xFFFF;
				int siteIdx = bc & 0xFFFF;
				sljit_sw packed = (((sljit_sw)methodId & 0xFFFF) << 32) | (((sljit_sw)dstKind & 0xFFFF) << 16) | ((sljit_sw)siteIdx & 0xFFFF);
				spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);

				load_vp(C, SLJIT_R1, a); /* fnObj pointer */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, packed);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, dst);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, P, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_call_closure));

				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_ints(C, &pm);
				reload_pinned_floats(C, &pm);
				break;
			}


			case ROP_CONST_VAL: {
				/* dst = vReg, a = tag, bc = constIdx */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, a);
				if (a == AVM2_TAG_INT || a == AVM2_TAG_BOOL) {
					int32_t iv = (bc >= 0 && bc < intConstCount) ? intConsts[bc] : 0;
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_IMM, iv);
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
				} else if (a == AVM2_TAG_FLOAT) {
					const double *fp = (bc >= 0 && bc < floatConstCount) ? &floatConsts[bc] : &floatConsts[0];
					static const double zVal = 0.0;
					if (bc < 0 || bc >= floatConstCount) fp = &zVal;
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)fp);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
				} else if (a == AVM2_TAG_OBJ) {
					/* Load pinned object from ctx->bundle->pinnedObjs[meta->objConstBase + bc] */
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), (sljit_sw)offsetof(Avm2SljitCtx, bundle));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2SljitBundle, pinnedObjs));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)sizeof(varray) + (sljit_sw)(meta->objConstBase + bc) * (sljit_sw)sizeof(void*));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				} else {
					static const double zVal2 = 0.0;
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&zVal2);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
				}
				break;
			}

			case ROP_CONST_OBJ: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), (sljit_sw)offsetof(Avm2SljitCtx, bundle));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2SljitBundle, pinnedObjs));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)sizeof(varray) + (sljit_sw)(meta->objConstBase + a) * (sljit_sw)sizeof(void*));
				store_vp(C, dst, SLJIT_R0);
				break;
			}

			case ROP_MOV_V: {
				if (dst != a) {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_R1, 0);

					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);

					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * (sljit_sw)sizeof(void*));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				}
				break;
			}

			case ROP_BOX_I: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, bc != 0 ? bc : AVM2_TAG_INT);
				if (bbHasConst && a >= 0 && a < nI && bbHasConst[a] && bbConstVal[a] == 0) {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_op1(C, SLJIT_MOV, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_IMM, 0);
				} else {
					load_vi(C, &pm, SLJIT_R1, a);
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				}
				break;
			}

			case ROP_BOX_F: {
				load_vf(C, &pm, SLJIT_FR0, a);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_FLOAT);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
				break;
			}

			case ROP_BOX_O: {
				load_vp(C, SLJIT_R1, a);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_OBJ);
				struct sljit_jump *jBoxNonNull = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_NULL);
				sljit_set_label(jBoxNonNull, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_R2, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				break;
			}

			case ROP_COERCE_O: {
				if (dst != a) {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * (sljit_sw)sizeof(void*));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
				}
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				struct sljit_jump *jDefO = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_UNDEFINED);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_NULL);
				sljit_set_label(jDefO, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_R1, 0);
				break;
			}

			case ROP_UNBOX_I: {
				/* Inline fast path for TAG_INT (4) & in-range TAG_FLOAT (5), cold C helper otherwise! */
				static const double kMinI32U = -2147483648.0;
				static const double kMaxI32U =  2147483647.0;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				struct sljit_jump *jIsIntUI = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_INT);
				struct sljit_jump *jColdUI  = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_FLOAT);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMinI32U);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				struct sljit_jump *jColdF1 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_LESS, SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMaxI32U);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				struct sljit_jump *jColdF2 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_GREATER, SLJIT_FR0, 0, SLJIT_FR1, 0);
				struct sljit_jump *jToConv = sljit_emit_jump(C, SLJIT_JUMP);

				sljit_set_label(jIsIntUI, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);

				sljit_set_label(jToConv, sljit_emit_label(C));
				int hwUI = find_pin_i(&pm, dst);
				int rUI = hwUI >= 0 ? hwUI : SLJIT_R1;
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, rUI, 0, SLJIT_FR0, 0);
				if (hwUI < 0) store_vi(C, &pm, dst, SLJIT_R1);
				struct sljit_jump *jDoneUI = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lColdUI = sljit_emit_label(C);
				sljit_set_label(jColdUI, lColdUI);
				sljit_set_label(jColdF1, lColdUI);
				sljit_set_label(jColdF2, lColdUI);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_unbox_i));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);

				sljit_set_label(jDoneUI, sljit_emit_label(C));
				break;
			}

			case ROP_UNBOX_F: {
				/* Inline fast path for TAG_INT (4) / TAG_FLOAT (5), cold C helper otherwise! */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_INT);
				struct sljit_jump *jColdUF = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				int hwUF = find_pin_f(&pm, dst);
				int fUF = hwUF >= 0 ? hwUF : SLJIT_FR0;
				sljit_emit_fop1(C, SLJIT_MOV_F64, fUF, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
				if (hwUF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
				struct sljit_jump *jDoneUF = sljit_emit_jump(C, SLJIT_JUMP);

				sljit_set_label(jColdUF, sljit_emit_label(C));
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_unbox_f));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);

				sljit_set_label(jDoneUF, sljit_emit_label(C));
				break;
			}

			case ROP_UNBOX_U: {
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_unbox_u));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_UNBOX_B: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_BOOL);
				struct sljit_jump *jColdUB = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 1);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
				sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R0, 0, SLJIT_FR0, 0);
				sljit_emit_op2u(C, SLJIT_SUB32 | SLJIT_SET_Z, SLJIT_R0, 0, SLJIT_IMM, 0);
				sljit_emit_op_flags(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_NOT_EQUAL);
				store_vi(C, &pm, dst, SLJIT_R0);
				struct sljit_jump *jDoneUB = sljit_emit_jump(C, SLJIT_JUMP);

				sljit_set_label(jColdUB, sljit_emit_label(C));
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(32, P, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_unbox_b));
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_RETURN_REG, 0);
				reload_pinned_floats(C, &pm);
				store_vi(C, &pm, dst, SLJIT_R0);

				sljit_set_label(jDoneUB, sljit_emit_label(C));
				break;
			}

			case ROP_UNBOX_O: {
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(P, P, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_unbox_o));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_RETURN_REG, 0);
				reload_pinned_floats(C, &pm);
				store_vp(C, dst, SLJIT_R0);
				break;
			}

			case ROP_COERCE_S:
			case ROP_CONVERT_S: {
				sljit_sw modeBit = (op == ROP_CONVERT_S) ? ((sljit_sw)1 << 30) : 0;
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, (bc & 0x3FFFFFFF) | modeBit);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_coerce_s));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_GET_SLOT_V: {
				/* dst=vReg, a=slotId, bc=packed(pc, refund, clipChildCheckBit) */
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				struct sljit_jump *jUnsetSV = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_UNSET);
				struct sljit_jump *jClipNullSV = NULL;
				if (meta->receiverIsClip) {
					jClipNullSV = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_NULL);
				}
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_R1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, 0);
				struct sljit_jump *jNotObjSV = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_OBJS);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * (sljit_sw)sizeof(void*));
				sljit_set_label(jNotObjSV, sljit_emit_label(C));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R2, 0);
				struct sljit_jump *jDoneSV = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lColdSV = sljit_emit_label(C);
				sljit_set_label(jUnsetSV, lColdSV);
				if (jClipNullSV != NULL) sljit_set_label(jClipNullSV, lColdSV);
				spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_this_slot_get));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_ints(C, &pm);
				reload_pinned_floats(C, &pm);

				sljit_set_label(jDoneSV, sljit_emit_label(C));
				break;
			}

			case ROP_SET_SLOT_V: {
				/* dst=slotId, a=srcVReg, bc=packedTypeAndPc */
				int sType = (bc >> 28) & 0xF;
				struct sljit_jump *jDoneSSV = NULL;
				struct sljit_jump *jColdH = NULL, *jColdHLib = NULL, *jColdT1 = NULL, *jColdT2 = NULL, *jColdT3 = NULL;
				if (sType == AVM2_TYPE_INT || sType == AVM2_TYPE_NUMBER || sType == AVM2_TYPE_BOOL) {
					static const double kMinI32S = -2147483648.0;
					static const double kMaxI32S =  2147483647.0;
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), 28);
					struct sljit_jump *jHostZeroS = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
					jColdH = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 3);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_obj_clip_off);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), (sljit_sw)offsetof(Avm2SljitCtx, slowIoObjs));
					jColdHLib = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)(63 * sizeof(void*)));
					sljit_set_label(jHostZeroS, sljit_emit_label(C));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
					int outTagS = AVM2_TAG_FLOAT;
					if (sType == AVM2_TYPE_INT) {
						outTagS = AVM2_TAG_INT;
						struct sljit_jump *jIntOk = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_INT);
						jColdT1 = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_FLOAT);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMinI32S);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
						jColdT2 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_LESS, SLJIT_FR0, 0, SLJIT_FR1, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)&kMaxI32S);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), 0);
						jColdT3 = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_GREATER, SLJIT_FR0, 0, SLJIT_FR1, 0);
						sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R1, 0, SLJIT_FR0, 0);
						sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
						struct sljit_jump *jWriteS = sljit_emit_jump(C, SLJIT_JUMP);
						sljit_set_label(jIntOk, sljit_emit_label(C));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
						sljit_set_label(jWriteS, sljit_emit_label(C));
					} else if (sType == AVM2_TYPE_NUMBER) {
						outTagS = AVM2_TAG_FLOAT;
						sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_INT);
						jColdT1 = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					} else {
						outTagS = AVM2_TAG_BOOL;
						jColdT1 = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_BOOL);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_TAGS);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, outTagS);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_SLOT_NUMS);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R2), 32);
					sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, 1);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 32, SLJIT_R1, 0);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), g_obj_dirtygen_off, SLJIT_R1, 0);
					jDoneSSV = sljit_emit_jump(C, SLJIT_JUMP);

					struct sljit_label *lColdSSV = sljit_emit_label(C);
					sljit_set_label(jColdH, lColdSSV);
					sljit_set_label(jColdHLib, lColdSSV);
					sljit_set_label(jColdT1, lColdSSV);
					if (jColdT2) sljit_set_label(jColdT2, lColdSSV);
					if (jColdT3) sljit_set_label(jColdT3, lColdSSV);
				}
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_this_slot_set));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				if (jDoneSSV) sljit_set_label(jDoneSSV, sljit_emit_label(C));
				break;
			}

			case ROP_PROP_GET_V:
			case ROP_PROP_GET_F:
			case ROP_PROP_GET_I: {
				int dstK = (op == ROP_PROP_GET_V) ? 0 : ((op == ROP_PROP_GET_F) ? 3 : 2);
				int siteIdxPG = bc & 0xFFFF;
				int isVR = (a >> 16) & 3;
				int rReg = a & 0xFFFF;
				struct sljit_jump *jDonePG = NULL;
				struct sljit_jump *jDoneFixed = NULL;
				struct sljit_jump *jColdPG[32];
				int nColdPG = 0;

				if (meta->wholeSites != NULL && siteIdxPG < meta->numWholeSites) {
					WholeSiteMeta *sitePG = &meta->wholeSites[siteIdxPG];
					WholePropWay *w0 = &sitePG->propWays[0];
					int cCode = sitePG->clipReadCode;
					int canClipF = (op == ROP_PROP_GET_F && (cCode == 1 || cCode == 2 || cCode == 3 || cCode == 4 || cCode == 6));
					int canStrLenI = (op == ROP_PROP_GET_I && (sitePG->flags & 8) != 0 && isVR != 2);
					int canClipI = (op == ROP_PROP_GET_I && (cCode == 8 || cCode == 9));
					if (op == ROP_PROP_GET_V || canClipF || canClipI || canStrLenI) {
						/* Load rObj into R1 using ONLY R0..R2 (never R3!) */
						if (isVR == 2) {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
						} else if (isVR == 1) {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * 4, SLJIT_IMM, AVM2_TAG_OBJ);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * (sljit_sw)sizeof(void*));
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						} else {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RP);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * (sljit_sw)sizeof(void*));
							if (!(rReg >= 0 && rReg < BB_PTR_CAP && bsc.ptrNonNull[rReg]))
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						}

						if (op == ROP_PROP_GET_V) {
							struct sljit_jump *jDoneStrLen = NULL;
							if ((sitePG->flags & 8) != 0 && isVR != 2) {
								struct sljit_jump *jNotStr = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_hl_string_type);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_str_len_off);
								sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_INT);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
								sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
								jDoneStrLen = sljit_emit_jump(C, SLJIT_JUMP);
								sljit_set_label(jNotStr, sljit_emit_label(C));
							}

							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));

							/* A cached instance slot needs no dynamic/record lookup. Guard the
							 * live first way, not a compile-time receiver. Null/unset values
							 * still need the clip-child and initialization checks in the helper. */
							if (isVR != 2 && g_obj_jithdr_off > 0) {
								struct sljit_jump *other = sljit_emit_cmp(C, SLJIT_NOT_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, WAY_FIXED_SLOT);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_icguard_off);
								struct sljit_jump *havePropGuard = sljit_emit_cmp(C, SLJIT_SIG_GREATER | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
								sljit_set_label(havePropGuard, sljit_emit_label(C));
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_SIG_LESS_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, 0);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), offsetof(WholePropWay, guardKey));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_jithdr_off);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), offsetof(WholePropWay, slotOrCode));
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_GREATER_EQUAL | SLJIT_32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), offsetof(Avm2ObjJitHdr, slotLen));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), OFF_HDR_SLOT_TAGS);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_LESS_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_NULL);
								struct sljit_jump *primitive = sljit_emit_cmp(C, SLJIT_NOT_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), OFF_HDR_SLOT_OBJS);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), SLJIT_POINTER_SHIFT);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R1), (sljit_sw)dst * sizeof(void*), SLJIT_R0, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_OBJ);
								sljit_emit_fset64(C, SLJIT_FR0, 0.0);
								struct sljit_jump *store = sljit_emit_jump(C, SLJIT_JUMP);
								sljit_set_label(primitive, sljit_emit_label(C));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), OFF_HDR_SLOT_NUMS);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R1), (sljit_sw)dst * sizeof(void*), SLJIT_IMM, 0);
								sljit_set_label(store, sljit_emit_label(C));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)dst * 4, SLJIT_R0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R1), (sljit_sw)dst * 8, SLJIT_FR0, 0);
								sljit_emit_op2(C, SLJIT_ADD32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_IMM, 1);
								jDoneFixed = sljit_emit_jump(C, SLJIT_JUMP);
								sljit_set_label(other, sljit_emit_label(C));
							}

							if (cCode == 8 || cCode == 9) {
								/* Fast inline MovieClip currentFrame (8) / totalFrames (9) */
								jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_CLIP_PROP);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
								if (cCode == 8) {
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_clip_curframe_off);
									sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
								} else {
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_clip_frames_off);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_arr_obj_len_off);
								}
								sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_INT);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
								sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
								jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
							} else {
								struct sljit_jump *jTryDyn = NULL;
								struct sljit_jump *jDoneRec = NULL;
								if (isVR != 2) {
									jTryDyn = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_REC_INLINE);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, recTagOff), SLJIT_IMM, 0);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_rec_hl_type);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), g_rec_values_off, SLJIT_IMM, 0);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), g_rec_read_off, SLJIT_IMM, 0);
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_rec_shape_off);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_shape_id_off);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
									sljit_emit_op2(C, SLJIT_OR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 0x60000000);
									jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));

									sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, recNumOff));
									sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 0);
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
									sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);

									sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, recTagOff));
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 0);
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), (sljit_sw)dst * 4, SLJIT_R0, 0);

									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, 0);
									struct sljit_jump *jRecNotObj = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_OBJ);
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
									sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, recObjOff));
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 0);
									sljit_set_label(jRecNotObj, sljit_emit_label(C));
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
									sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R2, 0);
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
									sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
									sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
									jDoneRec = sljit_emit_jump(C, SLJIT_JUMP);
									sljit_set_label(jTryDyn, sljit_emit_label(C));
								}

								/* Inline WAY_DYN_SHAPE on SwfAvm2Object */
								jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_DYN_SHAPE);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_icguard_off);
								struct sljit_jump *jHaveGk = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
								sljit_set_label(jHaveGk, sljit_emit_label(C));
								jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_jithdr_off);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, slotOrCode));
								jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynLen));

								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynNums));
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 3);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
								sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);

								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynTags));
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2);
								struct sljit_jump *jDynNotObj = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynObjs));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), (sizeof(void*) == 8) ? 3 : 2);
								struct sljit_jump *jDynObjLoaded = sljit_emit_jump(C, SLJIT_JUMP);
								sljit_set_label(jDynNotObj, sljit_emit_label(C));
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, 0);
								sljit_set_label(jDynObjLoaded, sljit_emit_label(C));

								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), (sljit_sw)dst * 4, SLJIT_R0, 0);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
								sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
								jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
								if (jDoneRec) {
									/* chain jDoneRec to shared exit below via label */
									struct sljit_label *lJoinDone = sljit_emit_label(C);
									sljit_set_label(jDoneRec, lJoinDone);
									sljit_set_label(jDonePG, lJoinDone);
									jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
								}
							}
							if (jDoneStrLen) {
								struct sljit_label *lJoinStr = sljit_emit_label(C);
								sljit_set_label(jDoneStrLen, lJoinStr);
								if (jDonePG) sljit_set_label(jDonePG, lJoinStr);
								jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
							}
						} else if (canStrLenI && !canClipI) {
							/* Inline ROP_PROP_GET_I for statically-typed String.length */
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_hl_string_type);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_str_len_off);
							store_vi(C, &pm, dst, SLJIT_R0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
							sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
							jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
						} else if (canClipI) {
							/* Inline ROP_PROP_GET_I for MovieClip currentFrame (8) / totalFrames (9) */
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));
							jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_CLIP_PROP);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
							if (cCode == 8) {
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_clip_curframe_off);
								sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							} else {
								sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_clip_frames_off);
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
								sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_arr_obj_len_off);
							}
							store_vi(C, &pm, dst, SLJIT_R0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
							sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
							jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
						} else {
							/* Inline ROP_PROP_GET_F for MovieClip x/y/scaleX/scaleY/alpha */
							int nodeOff = (cCode == 1) ? g_node_x_off : ((cCode == 2) ? g_node_y_off : ((cCode == 3) ? g_node_sx_off : ((cCode == 4) ? g_node_sy_off : g_node_alpha_off)));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));
							jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_CLIP_PROP);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_clip_node_off);
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), 0);
							struct sljit_jump *jNotVirtG = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)offsetof(hl_type, kind), SLJIT_IMM, HVIRTUAL);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(vvirtual, value));
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
							sljit_set_label(jNotVirtG, sljit_emit_label(C));
							jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_mem_node_hl_type);
							if (cCode == 1 || cCode == 2)
								jColdPG[nColdPG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), g_node_mat_off, SLJIT_IMM, 0);
							int hwPF = find_pin_f(&pm, dst);
							int fPF = hwPF >= 0 ? hwPF : SLJIT_FR0;
							sljit_emit_fop1(C, SLJIT_MOV_F64, fPF, 0, SLJIT_MEM1(SLJIT_R1), nodeOff);
							if (hwPF < 0) store_vf(C, &pm, dst, SLJIT_FR0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
							sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
							jDonePG = sljit_emit_jump(C, SLJIT_JUMP);
						}

						struct sljit_label *lColdPG = sljit_emit_label(C);
						for (int ci = 0; ci < nColdPG; ci++) sljit_set_label(jColdPG[ci], lColdPG);
					}
				}

				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, (bc & 0xFFFF) | (dstK << 16));
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_prop_get));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				if (op == ROP_PROP_GET_I) reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);
				if (jDoneFixed) sljit_set_label(jDoneFixed, sljit_emit_label(C));
				if (jDonePG) sljit_set_label(jDonePG, sljit_emit_label(C));
				break;
			}

			case ROP_PROP_SET_V:
			case ROP_PROP_SET_F:
			case ROP_PROP_SET_I: {
				int isBoolPS = (op == ROP_PROP_SET_I) && (((bc >> 16) & 1) != 0);
				int valK = (op == ROP_PROP_SET_V) ? 0 : ((op == ROP_PROP_SET_F) ? 3 : (isBoolPS ? 4 : 2));
				int siteIdxPS = bc & 0xFFFF;
				int isVR = (a >> 16) & 3;
				int rReg = a & 0xFFFF;
				struct sljit_jump *jDonePS = NULL;
				struct sljit_jump *jColdPS[24];
				int nColdPS = 0;

				if (meta->wholeSites != NULL && siteIdxPS < meta->numWholeSites && (op == ROP_PROP_SET_I || op == ROP_PROP_SET_F)) {
					WholeSiteMeta *sitePS = &meta->wholeSites[siteIdxPS];
					WholePropWay *w0 = &sitePS->propWays[0];
					int cwCode = sitePS->clipWriteCode;
					int canClipWF = (op == ROP_PROP_SET_F && (cwCode == 1 || cwCode == 2 || cwCode == 3 || cwCode == 4 || cwCode == 6));
					if (op == ROP_PROP_SET_I || canClipWF) {
						if (isVR == 2) {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
						} else if (isVR == 1) {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * 4, SLJIT_IMM, AVM2_TAG_OBJ);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * (sljit_sw)sizeof(void*));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						} else {
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RP);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rReg * (sljit_sw)sizeof(void*));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						}
						jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), 28);
						struct sljit_jump *jHostZeroPS = sljit_emit_cmp(C, (SLJIT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
						jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 3);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), (sljit_sw)offsetof(Avm2SljitCtx, slowIoObjs));
						jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)(63 * sizeof(void*)));
						sljit_set_label(jHostZeroPS, sljit_emit_label(C));

						if (op == ROP_PROP_SET_I) {
							/* Inline WAY_DYN_SHAPE int/bool write (hasHost == 0) */
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_DYN_SHAPE);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_icguard_off);
							struct sljit_jump *jHaveGkW = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
							sljit_set_label(jHaveGkW, sljit_emit_label(C));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_jithdr_off);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, slotOrCode));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)offsetof(Avm2ObjJitHdr, dynLen));

							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), 32);
							sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 32, SLJIT_R0, 0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), g_obj_dirtygen_off, SLJIT_R0, 0);

							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_jithdr_off);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dirtyFlag), SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, slotOrCode));

							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynTags));
							struct sljit_jump *jOldNotObj = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2, SLJIT_IMM, AVM2_TAG_OBJ);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 40, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynTags));
							sljit_set_label(jOldNotObj, sljit_emit_label(C));
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2, SLJIT_IMM, isBoolPS ? AVM2_TAG_BOOL : AVM2_TAG_INT);

							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynObjs));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), (sizeof(void*) == 8) ? 3 : 2, SLJIT_IMM, 0);

							load_vi(C, &pm, SLJIT_R0, dst);
							if (isBoolPS) {
								sljit_emit_op2u(C, SLJIT_SUB32 | SLJIT_SET_Z, SLJIT_R0, 0, SLJIT_IMM, 0);
								sljit_emit_op_flags(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_NOT_EQUAL);
							}
							sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R0, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynNums));
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 3, SLJIT_FR0, 0);
							jDonePS = sljit_emit_jump(C, SLJIT_JUMP);
						} else {
							/* Inline ROP_PROP_SET_F for MovieClip x/y/scaleX/scaleY/alpha (hasHost == 0) */
							int nodeWOff = (cwCode == 1) ? g_node_x_off : ((cwCode == 2) ? g_node_y_off : ((cwCode == 3) ? g_node_sx_off : ((cwCode == 4) ? g_node_sy_off : g_node_alpha_off)));
							load_vf(C, &pm, SLJIT_FR0, dst);
							jColdPS[nColdPS++] = sljit_emit_fcmp(C, SLJIT_UNORDERED, SLJIT_FR0, 0, SLJIT_FR0, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
							sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_CLIP_PROP);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R2, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), g_clip_node_off);
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R2, 0, SLJIT_IMM, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), 0);
							struct sljit_jump *jNotVirtW = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)offsetof(hl_type, kind), SLJIT_IMM, HVIRTUAL);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(vvirtual, value));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R2, 0, SLJIT_IMM, 0);
							sljit_set_label(jNotVirtW, sljit_emit_label(C));
							jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R2), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_mem_node_hl_type);
							if (cwCode == 1 || cwCode == 2)
								jColdPS[nColdPS++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R2), g_node_mat_off, SLJIT_IMM, 0);
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), nodeWOff, SLJIT_FR0, 0);
							sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), 32);
							sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 32, SLJIT_R0, 0);
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R1), g_obj_dirtygen_off, SLJIT_R0, 0);
							jDonePS = sljit_emit_jump(C, SLJIT_JUMP);
						}

						struct sljit_label *lColdPS = sljit_emit_label(C);
						for (int ci = 0; ci < nColdPS; ci++) sljit_set_label(jColdPS[ci], lColdPS);
					}
				}

				if (op == ROP_PROP_SET_I) spill_pin_i_if(C, &pm, dst);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, (bc & 0xFFFF) | (valK << 16));
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_prop_set));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				if (jDonePS) sljit_set_label(jDonePS, sljit_emit_label(C));
				break;
			}

			case ROP_LATE_GET_V:
			case ROP_LATE_SET_V: {
				/* Inline SLJIT machine-code fast-path for `Vector.<Number>`, `Vector.<uint>`, and `Vector.<int>`
				 * using ONLY R0..R2 and FR0..FR1 (zero C calls, zero XMM register spills on hit!). */
				int recvVL = (a >> 16) & 0xFFFF;
				int keyVL  = a & 0xFFFF;
				struct sljit_jump *jColdLV[24];
				int nColdLV = 0;
				struct sljit_jump *jDoneLV1 = NULL, *jDoneLV2 = NULL, *jDoneObj = NULL;

				if (g_swf_vec_hl_type != NULL && g_vec_fastkind_off >= 0) {
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
					jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)recvVL * 4, SLJIT_IMM, AVM2_TAG_OBJ);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)keyVL * 4);
					sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R2, 0, SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_INT);
					jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, 1);

					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)recvVL * (sljit_sw)sizeof(void*));
					jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
					jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_vec_hl_type);

					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
					sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)keyVL * 8);
					sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R2, 0, SLJIT_FR0, 0);
					sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR1, 0, SLJIT_R2, 0);
					jColdLV[nColdLV++] = sljit_emit_fcmp(C, SLJIT_UNORDERED_OR_NOT_EQUAL, SLJIT_FR0, 0, SLJIT_FR1, 0);

					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fastkind_off);
					if (op == ROP_LATE_GET_V) {
						/* Only a real SwfAvm2Object can skip Dynamic unboxing. Leave
						 * primitives, nulls, non-object storage and range errors to C. */
						struct sljit_jump *numeric = sljit_emit_cmp(C, SLJIT_NOT_EQUAL | SLJIT_32, SLJIT_R0, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_vec_objitems_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_arr_dyn_type);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_dyn_inner_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_arr_obj_type);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_GREATER_EQUAL | SLJIT_32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_arr_obj_len_off);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_obj_arr_off);
						sljit_emit_op2(C, SLJIT_ADD, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, sizeof(varray));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), SLJIT_POINTER_SHIFT);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * sizeof(void*), SLJIT_R1, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fset64(C, SLJIT_FR0, 0.0);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
						sljit_emit_op2(C, SLJIT_ADD32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_IMM, 1);
						jDoneObj = sljit_emit_jump(C, SLJIT_JUMP);
						sljit_set_label(numeric, sljit_emit_label(C));
						/* vecFastKind >= 2: Vector.<Number> (2) or Vector.<uint> (3) -> floatItems[idx] as AVM2_TAG_FLOAT */
						struct sljit_jump *jNotFltG = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 2);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fltitems_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_arr_f64_len_off);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_f64_bytes_off);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_FLOAT);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
						jDoneLV1 = sljit_emit_jump(C, SLJIT_JUMP);

						/* vecFastKind == 1: Vector.<int> -> intItems[idx] as AVM2_TAG_INT */
						sljit_set_label(jNotFltG, sljit_emit_label(C));
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_vec_intitems_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_arr_i32_len_off);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_i32_bytes_off);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 2);
						sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_INT);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
						jDoneLV2 = sljit_emit_jump(C, SLJIT_JUMP);
					} else {
						/* ROP_LATE_SET_V: dst is valV */
						struct sljit_jump *jNotFltS = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 2);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4);
						sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_INT);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fltitems_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_len_off);
						sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_bytes_off);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 3, SLJIT_FR0, 0);
						jDoneLV1 = sljit_emit_jump(C, SLJIT_JUMP);

						/* vecFastKind == 1: Vector.<int> with AVM2_TAG_INT value */
						sljit_set_label(jNotFltS, sljit_emit_label(C));
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_INT);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_intitems_off);
						jColdLV[nColdLV++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), g_arr_i32_len_off);
						sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
						sljit_emit_fop1(C, SLJIT_CONV_S32_FROM_F64, SLJIT_R1, 0, SLJIT_FR0, 0);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_arr_i32_bytes_off);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2, SLJIT_R1, 0);
						jDoneLV2 = sljit_emit_jump(C, SLJIT_JUMP);
					}
				}

				struct sljit_label *lColdLV = sljit_emit_label(C);
				for (int li = 0; li < nColdLV; li++) sljit_set_label(jColdLV[li], lColdLV);

				void *fnAddr = (op == ROP_LATE_GET_V) ? (void*)SLJIT_FUNC_ADDR(helper_late_get) : (void*)SLJIT_FUNC_ADDR(helper_late_set);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, (sljit_sw)fnAddr);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);

				struct sljit_label *lDoneLV = sljit_emit_label(C);
				if (jDoneObj) sljit_set_label(jDoneObj, lDoneLV);
				if (jDoneLV1) sljit_set_label(jDoneLV1, lDoneLV);
				if (jDoneLV2) sljit_set_label(jDoneLV2, lDoneLV);
				break;
			}

			case ROP_LATE_GET_IF:
			case ROP_LATE_GET_II:
			case ROP_LATE_SET_IF:
			case ROP_LATE_SET_II: {
				int recvVT = (a >> 16) & 0xFFFF;
				int idxIT  = a & 0xFFFF;
				int knownVK = (bc >> 28) & 3;
				int siteIdxLT = bc & 0xFFFF;
				struct sljit_jump *jColdLT[8];
				int nColdLT = 0;
				struct sljit_jump *jDoneLT1 = NULL, *jDoneLT2 = NULL;
				int lvSlot = (recvVT == leafVecV[0]) ? 0 : ((recvVT == leafVecV[1]) ? 1 : -1);

				if (lvSlot >= 0 && ((leafVecK[lvSlot] == 2 && (op == ROP_LATE_GET_IF || op == ROP_LATE_SET_IF))
					|| (leafVecK[lvSlot] == 1 && (op == ROP_LATE_GET_II || op == ROP_LATE_SET_II)))) {
					sljit_sw spOff = (lvSlot == 0) ? 16 : 24;
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_SP), spOff);
					jColdLT[nColdLT++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
					load_vi(C, &pm, SLJIT_R2, idxIT);
					int lenOffLV = (leafVecK[lvSlot] == 2) ? g_arr_f64_len_off : g_arr_i32_len_off;
					int bytesOffLV = (leafVecK[lvSlot] == 2) ? g_arr_f64_bytes_off : g_arr_i32_bytes_off;
					jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), lenOffLV);
					if (op == ROP_LATE_GET_IF) {
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), bytesOffLV);
						int hwDstF = find_pin_f(&pm, dst);
						if (hwDstF >= 0) {
							sljit_emit_fop1(C, SLJIT_MOV_F64, hwDstF, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
						} else {
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
							store_vf(C, &pm, dst, SLJIT_FR0);
						}
					} else if (op == ROP_LATE_SET_IF) {
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R0, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), bytesOffLV);
						int hwSrcF = find_pin_f(&pm, dst);
						if (hwSrcF >= 0) {
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 3, hwSrcF, 0);
						} else {
							load_vf(C, &pm, SLJIT_FR0, dst);
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R1, SLJIT_R0), 3, SLJIT_FR0, 0);
						}
					} else if (op == ROP_LATE_GET_II) {
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), bytesOffLV);
						int hwDstI = find_pin_i(&pm, dst);
						if (hwDstI >= 0) {
							sljit_emit_op1(C, SLJIT_MOV32, hwDstI, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 2);
						} else {
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 2);
							store_vi(C, &pm, dst, SLJIT_R0);
						}
					} else {
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), bytesOffLV);
						load_vi(C, &pm, SLJIT_R1, dst);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2, SLJIT_R1, 0);
					}
					jDoneLT1 = sljit_emit_jump(C, SLJIT_JUMP);
				} else if (g_swf_vec_hl_type != NULL && g_vec_fastkind_off >= 0) {
					if (knownVK == 0) {
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)recvVT * 4, SLJIT_IMM, AVM2_TAG_OBJ);
					}
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)recvVT * (sljit_sw)sizeof(void*));
					jColdLT[nColdLT++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
					if (knownVK == 0) {
						jColdLT[nColdLT++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_vec_hl_type);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fastkind_off);
					}
					load_vi(C, &pm, SLJIT_R2, idxIT);

					if (op == ROP_LATE_GET_IF) {
						if (knownVK == 1) jColdLT[nColdLT++] = sljit_emit_jump(C, SLJIT_JUMP);
						else if (knownVK == 0) jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_SIG_LESS | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 2);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fltitems_off);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_arr_f64_len_off);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_f64_bytes_off);
						int hwDstF = find_pin_f(&pm, dst);
						if (hwDstF >= 0) {
							sljit_emit_fop1(C, SLJIT_MOV_F64, hwDstF, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
						} else {
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 3);
							store_vf(C, &pm, dst, SLJIT_FR0);
						}
						jDoneLT1 = sljit_emit_jump(C, SLJIT_JUMP);
					} else if (op == ROP_LATE_GET_II) {
						if (knownVK >= 2) jColdLT[nColdLT++] = sljit_emit_jump(C, SLJIT_JUMP);
						else if (knownVK == 0) jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_vec_intitems_off);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), g_arr_i32_len_off);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_arr_i32_bytes_off);
						int hwDstI = find_pin_i(&pm, dst);
						if (hwDstI >= 0) {
							sljit_emit_op1(C, SLJIT_MOV32, hwDstI, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 2);
						} else {
							sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), 2);
							store_vi(C, &pm, dst, SLJIT_R0);
						}
						jDoneLT1 = sljit_emit_jump(C, SLJIT_JUMP);
					} else if (op == ROP_LATE_SET_IF) {
						if (knownVK != 0 && knownVK != 2) jColdLT[nColdLT++] = sljit_emit_jump(C, SLJIT_JUMP);
						else if (knownVK == 0) jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 2);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fltitems_off);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_len_off);
						sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R1, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_bytes_off);
						int hwSrcF = find_pin_f(&pm, dst);
						if (hwSrcF >= 0) {
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R0, SLJIT_R1), 3, hwSrcF, 0);
						} else {
							load_vf(C, &pm, SLJIT_FR0, dst);
							sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R0, SLJIT_R1), 3, SLJIT_FR0, 0);
						}
						jDoneLT1 = sljit_emit_jump(C, SLJIT_JUMP);
					} else { /* ROP_LATE_SET_II */
						if (knownVK == 3) jColdLT[nColdLT++] = sljit_emit_jump(C, SLJIT_JUMP);
						struct sljit_jump *jNotIntVecS = (knownVK == 2) ? sljit_emit_jump(C, SLJIT_JUMP)
							: ((knownVK == 1) ? NULL : sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_intitems_off);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), g_arr_i32_len_off);
						sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_arr_i32_bytes_off);
						load_vi(C, &pm, SLJIT_R1, dst);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2, SLJIT_R1, 0);
						jDoneLT1 = sljit_emit_jump(C, SLJIT_JUMP);

						if (jNotIntVecS) sljit_set_label(jNotIntVecS, sljit_emit_label(C));
						if (knownVK == 0) jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 2);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_vec_fltitems_off);
						jColdLT[nColdLT++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_len_off);
						sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
						load_vi(C, &pm, SLJIT_R1, dst);
						sljit_emit_fop1(C, SLJIT_CONV_F64_FROM_S32, SLJIT_FR0, 0, SLJIT_R1, 0);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_R2, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), g_arr_f64_bytes_off);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 3, SLJIT_FR0, 0);
						jDoneLT2 = sljit_emit_jump(C, SLJIT_JUMP);
					}
				}

				struct sljit_label *lColdLT = sljit_emit_label(C);
				for (int ti = 0; ti < nColdLT; ti++) sljit_set_label(jColdLT[ti], lColdLT);

				spill_pin_i_if(C, &pm, idxIT);
				if (op == ROP_LATE_SET_II) spill_pin_i_if(C, &pm, dst);
				spill_pinned_floats(C, &pm);
				void *fnTyped = (op == ROP_LATE_GET_IF) ? (void*)SLJIT_FUNC_ADDR(helper_late_get_if)
					: ((op == ROP_LATE_GET_II) ? (void*)SLJIT_FUNC_ADDR(helper_late_get_ii)
					: ((op == ROP_LATE_SET_IF) ? (void*)SLJIT_FUNC_ADDR(helper_late_set_if)
					: (void*)SLJIT_FUNC_ADDR(helper_late_set_ii)));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, siteIdxLT);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, (sljit_sw)fnTyped);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				if (op == ROP_LATE_GET_II) reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);

				struct sljit_label *lDoneLT = sljit_emit_label(C);
				if (jDoneLT1) sljit_set_label(jDoneLT1, lDoneLT);
				if (jDoneLT2) sljit_set_label(jDoneLT2, lDoneLT);
				break;
			}

			case ROP_LEX_GET_V: {
				struct sljit_jump *jDoneLG = NULL;
				struct sljit_jump *jColdLG[16];
				int nColdLG = 0;
				if (meta->wholeSites != NULL && a >= 0 && a < meta->numWholeSites) {
					WholeSiteMeta *siteLG = &meta->wholeSites[a];
					WholePropWay *w0 = &siteLG->propWays[0];
					int cCode = siteLG->clipReadCode;
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_THIS_OBJ);
					jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
					jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_obj_hl_type);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)w0);
					sljit_emit_op1(C, SLJIT_MOV32_S16, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, kind));
					if (cCode == 1 || cCode == 2 || cCode == 3 || cCode == 4 || cCode == 6) {
						int nodeOff = (cCode == 1) ? g_node_x_off : ((cCode == 2) ? g_node_y_off : ((cCode == 3) ? g_node_sx_off : ((cCode == 4) ? g_node_sy_off : g_node_alpha_off)));
						jColdLG[nColdLG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_CLIP_PROP);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
						jColdLG[nColdLG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clip_off);
						jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_clip_node_off);
						jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), 0);
						struct sljit_jump *jNotVirtLG = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)offsetof(hl_type, kind), SLJIT_IMM, HVIRTUAL);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(vvirtual, value));
						jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						sljit_set_label(jNotVirtLG, sljit_emit_label(C));
						jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_mem_node_hl_type);
						if (cCode == 1 || cCode == 2)
							jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), g_node_mat_off, SLJIT_IMM, 0);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), nodeOff);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_FLOAT);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
						sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
						jDoneLG = sljit_emit_jump(C, SLJIT_JUMP);
					} else {
						jColdLG[nColdLG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, WAY_DYN_SHAPE);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_icguard_off);
						struct sljit_jump *jGkLG = sljit_emit_cmp(C, (SLJIT_SIG_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), g_obj_clipguard_off);
						sljit_set_label(jGkLG, sljit_emit_label(C));
						jColdLG[nColdLG++] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, guardKey));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), g_obj_jithdr_off);
						jColdLG[nColdLG++] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
						sljit_emit_op1(C, SLJIT_MOV_U32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R2), (sljit_sw)offsetof(WholePropWay, slotOrCode));
						jColdLG[nColdLG++] = sljit_emit_cmp(C, (SLJIT_GREATER_EQUAL | SLJIT_32), SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynLen));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynNums));
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 3);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
						sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8, SLJIT_FR0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynTags));
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM2(SLJIT_R0, SLJIT_R2), 2);
						struct sljit_jump *jNotObjLG = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, AVM2_TAG_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)offsetof(Avm2ObjJitHdr, dynObjs));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM2(SLJIT_R1, SLJIT_R2), (sizeof(void*) == 8) ? 3 : 2);
						struct sljit_jump *jObjDoneLG = sljit_emit_jump(C, SLJIT_JUMP);
						sljit_set_label(jNotObjLG, sljit_emit_label(C));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_IMM, 0);
						sljit_set_label(jObjDoneLG, sljit_emit_label(C));
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), (sljit_sw)dst * 4, SLJIT_R0, 0);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
						sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R2), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_R1, 0);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS);
						sljit_emit_op2(C, SLJIT_ADD32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
						sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_S0), OFF_CTX_FIELD_HITS, SLJIT_R0, 0);
						jDoneLG = sljit_emit_jump(C, SLJIT_JUMP);
					}
					struct sljit_label *lColdLG = sljit_emit_label(C);
					for (int ci = 0; ci < nColdLG; ci++) sljit_set_label(jColdLG[ci], lColdLG);
				}
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS3(W, P, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_lex_get));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				if (jDoneLG) sljit_set_label(jDoneLG, sljit_emit_label(C));
				break;
			}

			case ROP_DYN_ADD: {
				int rhsV = bc & 0x3FF;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R1, 0, SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_BOOL);
				struct sljit_jump *jColdA1 = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, 2);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rhsV * 4);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R2, 0, SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_BOOL);
				struct sljit_jump *jColdA2 = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, 2);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)a * 8);
				sljit_emit_fop2(C, SLJIT_ADD_F64, SLJIT_FR0, 0, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R1), (sljit_sw)rhsV * 8);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_FLOAT);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R1), (sljit_sw)dst * 8, SLJIT_FR0, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*), SLJIT_IMM, 0);
				struct sljit_jump *jDoneAdd = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lColdAdd = sljit_emit_label(C);
				sljit_set_label(jColdA1, lColdAdd);
				sljit_set_label(jColdA2, lColdAdd);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | ((uint16_t)dst));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_dyn_add));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);

				sljit_set_label(jDoneAdd, sljit_emit_label(C));
				break;
			}

			case ROP_NEW_REC: {
				int shapeIdxNR = (a >= 0) ? (a & 0xFFFF) : a;
				int scopedP1NR = (a >= 0) ? ((a >> 16) & 0xFF) : 0;
				if (shapeIdxNR >= 0 && bc >= 0 && bc < meta->numCallSites && meta->callSiteCounts[bc] >= 0 && meta->callSiteCounts[bc] <= 4 && g_swf_rec_hl_type != NULL) {
					int argOffNR = meta->callSiteOffsets[bc];
					int argCntNR = meta->callSiteCounts[bc];
					const int32_t *flatNR = meta->callArgsFlat + argOffNR;
					for (int k = 0; k < argCntNR; k++) {
						int ak = (flatNR[k] >> 16) & 0xFF;
						if (ak == 2 || ak == 4)
							spill_pin_i_if(C, &pm, flatNR[k] & 0xFFFF);
					}
					spill_pinned_floats(C, &pm);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
					sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)scopedP1NR) << 24) | (((sljit_sw)argCntNR & 0xFF) << 16) | ((uint16_t)dst));
					sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, (sljit_sw)(meta->objConstBase + shapeIdxNR));
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R3, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)flatNR);
					sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, P), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_new_rec_fast));
					reload_pinned_floats(C, &pm);
					break;
				}
				/* Fall through to generic helper_new_rec for >4-prop records */
				spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | ((uint16_t)dst));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, shapeIdxNR);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_new_rec));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pinned_floats(C, &pm);
				break;
			}
			case ROP_DYN_EQ: {
				/* Inline fast-path for numeric equality & non-strict null/undefined checks */
				int rhsVE = bc & 0x3FF;
				int isStrE = (bc >> 10) & 1;
				int isNeqE = (bc >> 11) & 1;
				struct sljit_jump *jDoneEQ = NULL;
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 4);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rhsVE * 4);
				/* Check if both are TAG_INT (4) or TAG_FLOAT (5) */
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R0, 0, SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_INT);
				struct sljit_jump *jNotNumL = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
				sljit_emit_op2(C, SLJIT_SUB32, SLJIT_R0, 0, SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_INT);
				struct sljit_jump *jNotNumR = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R0, 0, SLJIT_IMM, 1);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * 8);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)rhsVE * 8);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_IMM, isNeqE ? 0 : 1);
				struct sljit_jump *jNumEq = sljit_emit_fcmp(C, SLJIT_ORDERED_EQUAL, SLJIT_FR0, 0, SLJIT_FR1, 0);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_IMM, isNeqE ? 1 : 0);
				sljit_set_label(jNumEq, sljit_emit_label(C));
				store_vi(C, &pm, dst, SLJIT_R0);
				struct sljit_jump *jNumDone = sljit_emit_jump(C, SLJIT_JUMP);

				struct sljit_label *lTryNullEQ = sljit_emit_label(C);
				sljit_set_label(jNotNumL, lTryNullEQ);
				sljit_set_label(jNotNumR, lTryNullEQ);
				struct sljit_jump *jColdEQ1 = NULL, *jColdEQ2 = NULL;
				if (!isStrE) {
					/* Fast non-strict comparison when rhs is null/undefined (tag <= 2): TAG_OBJ with non-null, non-undef ptr -> not equal! */
					jColdEQ1 = sljit_emit_cmp(C, (SLJIT_GREATER | SLJIT_32), SLJIT_R2, 0, SLJIT_IMM, AVM2_TAG_NULL);
					struct sljit_jump *jLhsIsNull = sljit_emit_cmp(C, (SLJIT_LESS_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_NULL);
					struct sljit_jump *jLhsNotObj = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_R1, 0, SLJIT_IMM, AVM2_TAG_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
					sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)a * (sljit_sw)sizeof(void*));
					struct sljit_jump *jObjPtrNull = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, 0);
					jColdEQ2 = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R0, 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_avm2_undef_obj);
					sljit_set_label(jLhsNotObj, sljit_emit_label(C));
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_IMM, isNeqE ? 1 : 0);
					struct sljit_jump *jStoreNullRes = sljit_emit_jump(C, SLJIT_JUMP);
					struct sljit_label *lIsNullRes = sljit_emit_label(C);
					sljit_set_label(jLhsIsNull, lIsNullRes);
					sljit_set_label(jObjPtrNull, lIsNullRes);
					sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_IMM, isNeqE ? 0 : 1);
					sljit_set_label(jStoreNullRes, sljit_emit_label(C));
					store_vi(C, &pm, dst, SLJIT_R0);
					jDoneEQ = sljit_emit_jump(C, SLJIT_JUMP);
				}
				struct sljit_label *lColdEQ = sljit_emit_label(C);
				if (jColdEQ1) sljit_set_label(jColdEQ1, lColdEQ);
				if (jColdEQ2) sljit_set_label(jColdEQ2, lColdEQ);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | ((uint16_t)dst));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_dyn_eq));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);
				struct sljit_label *lEndEQ = sljit_emit_label(C);
				sljit_set_label(jNumDone, lEndEQ);
				if (jDoneEQ) sljit_set_label(jDoneEQ, lEndEQ);
				break;
			}
			case ROP_NEW_ARR:
			case ROP_DYN_CMP:
			case ROP_CALL_DYN: {
				void *fnAddr = (op == ROP_NEW_REC) ? (void*)SLJIT_FUNC_ADDR(helper_new_rec)
					: ((op == ROP_NEW_ARR) ? (void*)SLJIT_FUNC_ADDR(helper_new_arr)
					: ((op == ROP_DYN_EQ)  ? (void*)SLJIT_FUNC_ADDR(helper_dyn_eq)
					: ((op == ROP_DYN_CMP) ? (void*)SLJIT_FUNC_ADDR(helper_dyn_cmp)
					: (void*)SLJIT_FUNC_ADDR(helper_call_dyn))));
				if (op == ROP_NEW_REC || op == ROP_NEW_ARR || op == ROP_CALL_DYN)
					spill_pinned_ints(C, &pm);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | ((uint16_t)dst));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, bc);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, (sljit_sw)fnAddr);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				if (op == ROP_DYN_EQ || op == ROP_DYN_CMP || op == ROP_CALL_DYN)
					reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_STR_EQ: {
				int rhsP = bc & 0x00FFFFFF;
				int isNe = (bc >> 24) & 1;
				spill_pinned_floats(C, &pm);
				load_vp(C, SLJIT_R0, a);
				load_vp(C, SLJIT_R1, rhsP);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(32, P, P), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_str_eq));
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_RETURN_REG, 0);
				if (isNe) sljit_emit_op2(C, SLJIT_XOR32, SLJIT_R0, 0, SLJIT_R0, 0, SLJIT_IMM, 1);
				reload_pinned_floats(C, &pm);
				store_vi(C, &pm, dst, SLJIT_R0);
				break;
			}

			case ROP_TYPEOF_S: {
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, a);
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS2(P, P, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_typeof_s));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_RETURN_REG, 0);
				reload_pinned_floats(C, &pm);
				store_vp(C, dst, SLJIT_R0);
				break;
			}

			case ROP_IS_TYPE:
			case ROP_AS_TYPE:
			case ROP_COERCE_TYPE: {
				int cop = (op == ROP_IS_TYPE) ? WCOERCE_IS_TYPE : ((op == ROP_AS_TYPE) ? WCOERCE_AS_TYPE : WCOERCE_COERCE_TYPE);
				spill_pinned_floats(C, &pm);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_S0, 0);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_IMM, (((sljit_sw)methodId & 0xFFFF) << 16) | (dst & 0xFFFF));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R2, 0, SLJIT_IMM, a);
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R3, 0, SLJIT_IMM, (bc & 0xFFFF) | (cop << 16));
				sljit_emit_icall(C, SLJIT_CALL, SLJIT_ARGS4(W, P, W, W, W), SLJIT_IMM, SLJIT_FUNC_ADDR(helper_type_op));
				sljit_emit_op1(C, SLJIT_MOV, SLJIT_R1, 0, SLJIT_RETURN_REG, 0);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_S1, 0, SLJIT_MEM1(SLJIT_R0), 0);
				trapPropJmps[nPropJ++] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
				if (op == ROP_IS_TYPE) reload_pin_i_if(C, &pm, dst);
				reload_pinned_floats(C, &pm);
				break;
			}

			case ROP_RET_V: {
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R2, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 0, SLJIT_S1, 0);

				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4);
				sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R2), 24, SLJIT_R1, 0);

				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_NUM);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_FR0, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 8);
				sljit_emit_fop1(C, SLJIT_MOV_F64, SLJIT_MEM1(SLJIT_R2), 16, SLJIT_FR0, 0);

				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*));
				sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RET_OBJ, SLJIT_R1, 0);
				sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);
				break;
			}

			default:
				/* Unsupported RegOp -> abort compilation cleanly so RegIR fallback runs */
				sljit_free_compiler(C);
				free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes);
				free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps);
				return NULL;
		}
		if ((leafVecV[0] >= 0 || leafVecV[1] >= 0)
			&& (op == ROP_CONST_VAL || op == ROP_MOV_V || op == ROP_BOX_O || op == ROP_COERCE_O
				|| op == ROP_GET_SLOT_V || op == ROP_PROP_GET_V || op == ROP_LATE_GET_V || op == ROP_LEX_GET_V
				|| op == ROP_AS_TYPE || op == ROP_COERCE_TYPE)
			&& (dst == leafVecV[0] || dst == leafVecV[1])) {
			int lvs = (dst == leafVecV[0]) ? 0 : 1;
			sljit_sw spOff = (lvs == 0) ? 16 : 24;
			struct sljit_jump *jSkipLV[4];
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spOff, SLJIT_IMM, 0);
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_TAG);
			jSkipLV[0] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * 4, SLJIT_IMM, AVM2_TAG_OBJ);
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_RV_OBJ);
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R0), (sljit_sw)dst * (sljit_sw)sizeof(void*));
			jSkipLV[1] = sljit_emit_cmp(C, SLJIT_EQUAL, SLJIT_R1, 0, SLJIT_IMM, 0);
			jSkipLV[2] = sljit_emit_cmp(C, SLJIT_NOT_EQUAL, SLJIT_MEM1(SLJIT_R1), 0, SLJIT_IMM, (sljit_sw)(uintptr_t)g_swf_vec_hl_type);
			jSkipLV[3] = sljit_emit_cmp(C, (SLJIT_NOT_EQUAL | SLJIT_32), SLJIT_MEM1(SLJIT_R1), g_vec_fastkind_off, SLJIT_IMM, leafVecK[lvs]);
			if (leafVecW[lvs])
				sljit_emit_op1(C, SLJIT_MOV32_U8, SLJIT_MEM1(SLJIT_R1), g_vec_dirty_off, SLJIT_IMM, 1);
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R1, 0, SLJIT_MEM1(SLJIT_R1), leafVecK[lvs] == 2 ? g_vec_fltitems_off : g_vec_intitems_off);
			sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_MEM1(SLJIT_SP), spOff, SLJIT_R1, 0);
			struct sljit_label *lSkipLV = sljit_emit_label(C);
			for (int k = 0; k < 4; k++) sljit_set_label(jSkipLV[k], lSkipLV);
		}
		if (bbHasConst && op != ROP_CONST_I) {
			if (op == ROP_CALL_SELF || op == ROP_CALL_OBJ || op == ROP_CALL_CLOSURE || (op >= ROP_CONST_VAL && op <= ROP_RET_V) || (op >= ROP_LATE_GET_IF && op <= ROP_LATE_SET_II)) {
				memset(bbHasConst, 0, (size_t)nI);
			} else if (dst >= 0 && dst < nI) {
				switch (op) {
					case ROP_MOV_I: case ROP_F2I:
					case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I: case ROP_MOD_I:
					case ROP_NEG_I: case ROP_INCR_I: case ROP_DECR_I:
					case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
					case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
					case ROP_BITNOT_I: case ROP_NOT_B:
					case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
					case ROP_CMP_I: case ROP_CMP_F: case ROP_CMP_P:
					case ROP_GET_SLOT_I: case ROP_GET_OBJ_SLOT_I:
					case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
					case ROP_VEC_LEN: case ROP_VEC_GET_I: case ROP_ARR_GET_I:
						bbHasConst[dst] = 0;
						break;
					default:
						break;
				}
			}
		}
		switch (op) {
			case ROP_GET_SLOT_I: case ROP_GET_SLOT_F:
			case ROP_SET_SLOT_I: case ROP_SET_SLOT_F: case ROP_SET_SLOT_O:
			case ROP_GET_OBJ_SLOT_I: case ROP_GET_OBJ_SLOT_F: case ROP_GET_OBJ_SLOT_O:
			case ROP_SET_OBJ_SLOT_I: case ROP_SET_OBJ_SLOT_F: case ROP_SET_OBJ_SLOT_O:
				/* Handled inline above */
				break;
			case ROP_NOP: case ROP_LABEL: case ROP_GAS_CHARGE: case ROP_CHECK_NONNULL_P:
			case ROP_MOPS_SI8: case ROP_MOPS_SI16: case ROP_MOPS_SI32:
			case ROP_MOPS_SF32: case ROP_MOPS_SF64:
			case ROP_VEC_SET_I: case ROP_VEC_SET_F:
			case ROP_JMP: case ROP_JNZ_I: case ROP_JZ_I:
			case ROP_JCC_I: case ROP_JCC_F: case ROP_JCC_P:
			case ROP_RET_VOID: case ROP_RET_I: case ROP_RET_F: case ROP_RET_O: case ROP_RET_V:
			case ROP_CONST_VAL: case ROP_MOV_V:
			case ROP_BOX_I: case ROP_BOX_F: case ROP_BOX_O: case ROP_COERCE_O:
			case ROP_LATE_GET_V:
				break;
			case ROP_CONST_I: case ROP_MOV_I: case ROP_F2I:
			case ROP_ADD_I: case ROP_SUB_I: case ROP_MUL_I: case ROP_MOD_I:
			case ROP_AND_I: case ROP_OR_I: case ROP_XOR_I:
			case ROP_SHL_I: case ROP_SHR_I: case ROP_USHR_I:
			case ROP_NEG_I: case ROP_INCR_I: case ROP_DECR_I:
			case ROP_BITNOT_I: case ROP_NOT_B:
			case ROP_SIGN1_I: case ROP_SIGN8_I: case ROP_SIGN16_I:
			case ROP_CMP_I: case ROP_CMP_F: case ROP_CMP_P:
			case ROP_MOPS_LI8: case ROP_MOPS_LI16: case ROP_MOPS_LI32:
			case ROP_VEC_LEN: case ROP_VEC_GET_I: case ROP_ARR_GET_I: case ROP_LATE_GET_II:
				bb_invalidate_vi(&bsc, dst);
				break;
			case ROP_CONST_F: case ROP_MOV_F: case ROP_I2F: case ROP_U2F:
			case ROP_ADD_F: case ROP_SUB_F: case ROP_MUL_F: case ROP_DIV_F: case ROP_MOD_F:
			case ROP_NEG_F: case ROP_MATH_ABS_F: case ROP_MATH_MIN_F: case ROP_MATH_MAX_F:
			case ROP_MATH_UNARY_F: case ROP_MATH_BINARY_F:
			case ROP_MOPS_LF32: case ROP_MOPS_LF64: case ROP_VEC_GET_F: case ROP_LATE_GET_IF:
				bb_invalidate_vf(&bsc, dst);
				break;
			case ROP_CONST_NULL: case ROP_MOV_P: case ROP_CONST_OBJ:
				bb_invalidate_vp(&bsc, dst);
				break;
			case ROP_THIS_P:
				bb_invalidate_vp(&bsc, dst);
				if (dst >= 0 && dst < BB_PTR_CAP) bsc.ptrNonNull[dst] = 1;
				break;
			default:
				bb_slot_clear(&bsc);
				break;
		}
	}

	if (isTarget[opCount]) {
		pcLabels[opCount] = sljit_emit_label(C);
	}
	/* Implicit fallthrough return 0 */
	sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
	sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
	sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 0);

	/* Emit shared cold trap epilogues */
	if (nGasJ > 0) {
		struct sljit_label *l = sljit_emit_label(C);
		for (int i = 0; i < nGasJ; i++) sljit_set_label(trapGasJmps[i], l);
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 8, SLJIT_IMM, 1);
		sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 1);
	}
	if (nMopsJ > 0) {
		struct sljit_label *l = sljit_emit_label(C);
		for (int i = 0; i < nMopsJ; i++) sljit_set_label(trapMopsJmps[i], l);
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 8, SLJIT_IMM, 3);
		sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 3);
	}
	if (nVNullJ > 0) {
		struct sljit_label *l = sljit_emit_label(C);
		for (int i = 0; i < nVNullJ; i++) sljit_set_label(trapVNullJmps[i], l);
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 8, SLJIT_IMM, 4);
		sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 4);
	}
	if (nVOobJ > 0) {
		struct sljit_label *l = sljit_emit_label(C);
		for (int i = 0; i < nVOobJ; i++) sljit_set_label(trapVOobJmps[i], l);
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 0, SLJIT_S1, 0);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_MEM1(SLJIT_R0), 8, SLJIT_IMM, 5);
		sljit_emit_return(C, SLJIT_MOV, SLJIT_IMM, 5);
	}
	if (nPropJ > 0) {
		struct sljit_label *l = sljit_emit_label(C);
		for (int i = 0; i < nPropJ; i++) sljit_set_label(trapPropJmps[i], l);
		sljit_emit_op1(C, SLJIT_MOV_P, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_S0), OFF_CTX_VM_STATE);
		sljit_emit_op1(C, SLJIT_MOV32, SLJIT_R0, 0, SLJIT_MEM1(SLJIT_R0), 8);
		sljit_emit_return(C, SLJIT_MOV, SLJIT_R0, 0);
	}

	/* Patch local branches */
	for (int i = 0; i < numFixes; i++) {
		int t = fixes[i].targetPc;
		if (t >= 0 && t <= opCount && pcLabels[t] != NULL) {
			sljit_set_label(fixes[i].jmp, pcLabels[t]);
		}
	}

	void *execCode = sljit_generate_code(C, 0, NULL);
	if (outSize) *outSize = sljit_get_generated_code_size(C);
	sljit_free_compiler(C);

	free(mCode); free(isTarget); free(pureBbImm); free(constPinIdxF); free(leafObjDom0); free(leafObjDom1); free(bbHasConst); free(bbConstVal); free(pcLabels); free(fixes);
	free(trapGasJmps); free(trapMopsJmps); free(trapVNullJmps); free(trapVOobJmps); free(trapPropJmps);
	return (SljitMethodFn)execCode;
}

/* =========================================================================
 * Public HashLink C Primitives (Works identically in HL/C & .hdll on x64/ARM64)
 * ========================================================================= */

HL_PRIM vbyte* HL_NAME(arch_name)(void) {
	/* Keep the existing primitive signature for projects with older HL/C archives. */
	const char *arch = sljit_get_platform_name();
	static const char wholeAbi[] = " | whole-abi=3";
	size_t archLen = strlen(arch);
	char name[128];
	if (archLen + sizeof(wholeAbi) > sizeof(name)) return (vbyte*)arch;
	memcpy(name, arch, archLen);
	memcpy(name + archLen, wholeAbi, sizeof(wholeAbi));
	return hl_copy_bytes((const vbyte*)name, (int)(archLen + sizeof(wholeAbi)));
}

HL_PRIM vbyte* HL_NAME(alloc_bundle)(int methodCount) {
	if (methodCount <= 0) return NULL;
	Avm2SljitBundle *b = (Avm2SljitBundle*)calloc(1, sizeof(Avm2SljitBundle));
	if (!b) return NULL;
	b->methodCount = methodCount;
	b->isAlive = 1;
	b->methods = (Avm2SljitMethodMeta*)calloc((size_t)methodCount, sizeof(Avm2SljitMethodMeta));
	if (!b->methods) {
		free(b);
		return NULL;
	}
	b->prevBundle = NULL;
	b->nextBundle = g_active_bundles_head;
	if (g_active_bundles_head != NULL)
		g_active_bundles_head->prevBundle = b;
	g_active_bundles_head = b;
	return (vbyte*)b;
}

HL_PRIM bool HL_NAME(compile_method)(
	vbyte *bundlePtr,
	int methodId,
	vbyte *metaInts,       /* [numIntRegs, numFloatRegs, paramCount, retKind, retTag, numCallSites, intConstCount, floatConstCount, opCount] */
	vbyte *paramKindsPtr,  /* int32[paramCount] */
	vbyte *codePtr,        /* int32[opCount * 4] */
	vbyte *intConstsPtr,   /* int32[intConstCount] */
	vbyte *floatConstsPtr, /* double[floatConstCount] */
	vbyte *callOffsetsPtr, /* int32[numCallSites] */
	vbyte *callCountsPtr,  /* int32[numCallSites] */
	vbyte *callArgsFlatPtr,/* int32[totalCallArgs] */
	int totalCallArgs
) {
	if (!bundlePtr) return false;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (methodId < 0 || methodId >= b->methodCount) return false;

	const int32_t *hdr = (const int32_t*)metaInts;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	m->numIntRegs    = hdr[0];
	m->numFloatRegs  = hdr[1];
	m->paramCount    = hdr[2] > 32 ? 32 : hdr[2];
	m->retKind       = hdr[3];
	m->retTag        = hdr[4];
	m->numCallSites  = hdr[5];
	int intConstCnt  = hdr[6];
	int fltConstCnt  = hdr[7];
	int opCount      = hdr[8];
	m->numPtrRegs    = hdr[9];
	m->methodNameId  = hdr[10];
	/* Older HL bytecode ends the method header at the writesAnySlot flag. */
	const bool hasLocalCounts = (hdr[11] & 0x40000000) != 0;
	m->writesAnySlot = hdr[11] & 1;
	m->numLocalIntRegs   = hasLocalCounts ? hdr[12] : m->numIntRegs;
	m->numLocalFloatRegs = hasLocalCounts ? hdr[13] : m->numFloatRegs;
	m->numLocalPtrRegs   = hasLocalCounts ? hdr[14] : m->numPtrRegs;

	if (m->paramCount > 0 && paramKindsPtr) {
		const int32_t *pkIn = (const int32_t*)paramKindsPtr;
		for (int i = 0; i < m->paramCount; i++) {
			m->paramKinds[i]      = pkIn[i] & 0xFFFF;
			m->paramExpectedVt[i] = (pkIn[i] >> 16) & 0xFFFF;
		}
	}

	/* Copy float constants to heap owned by method so CONST_F pointers remain permanently valid! */
	double *ownedFloats = NULL;
	if (fltConstCnt > 0 && floatConstsPtr) {
		ownedFloats = (double*)malloc((size_t)fltConstCnt * sizeof(double));
		memcpy(ownedFloats, floatConstsPtr, (size_t)fltConstCnt * sizeof(double));
	}

	if (m->numCallSites > 0) {
		m->callSiteOffsets = (int32_t*)malloc((size_t)m->numCallSites * sizeof(int32_t));
		m->callSiteCounts  = (int32_t*)malloc((size_t)m->numCallSites * sizeof(int32_t));
		m->callSiteObjIc   = (CallObjSiteIc*)calloc((size_t)m->numCallSites, sizeof(CallObjSiteIc));
		memcpy(m->callSiteOffsets, callOffsetsPtr, (size_t)m->numCallSites * sizeof(int32_t));
		memcpy(m->callSiteCounts,  callCountsPtr,  (size_t)m->numCallSites * sizeof(int32_t));
		if (totalCallArgs > 0 && callArgsFlatPtr) {
			m->callArgsFlat = (int32_t*)malloc((size_t)totalCallArgs * sizeof(int32_t));
			memcpy(m->callArgsFlat, callArgsFlatPtr, (size_t)totalCallArgs * sizeof(int32_t));
		}
	}

	m->fn = compile_reg_method(
		methodId, m,
		(const int32_t*)codePtr, opCount,
		(const int32_t*)intConstsPtr, intConstCnt,
		ownedFloats, fltConstCnt,
		&m->codeSize
	);
	if (m->fn != NULL) {
		m->ownedFloats = ownedFloats;
		g_live_sljit_code_bytes += (int32_t)m->codeSize;
		return true;
	}
	if (ownedFloats != NULL) free(ownedFloats);
	m->ownedFloats = NULL;
	m->codeSize = 0;
	return false;
}

#define TLS_CTX_STACK_CAP 16
#if defined(_MSC_VER)
#define AVM2_TLS __declspec(thread)
#else
#define AVM2_TLS _Thread_local
#endif
static AVM2_TLS Avm2SljitCtx tls_sljit_ctx_stack[TLS_CTX_STACK_CAP];
static AVM2_TLS int tls_sljit_depth = 0;
static AVM2_TLS Avm2SljitCtx *tls_active_ctx = NULL;

static void clear_freed_vtable_from_active_ics(int freedVt) {
	for (Avm2SljitBundle *ob = g_active_bundles_head; ob != NULL; ob = ob->nextBundle) {
		if (!ob->methods) continue;
		for (int mi = 0; mi < ob->methodCount; mi++) {
			Avm2SljitMethodMeta *om = &ob->methods[mi];
			if (om->callSiteObjIc == NULL || om->numCallSites <= 0) continue;
			for (int si = 0; si < om->numCallSites; si++) {
				CallObjSiteIc *ic = &om->callSiteObjIc[si];
				if (ic->vt0 == freedVt) { ic->vt0 = 0; ic->mid0 = 0; }
				if (ic->vt1 == freedVt) { ic->vt1 = 0; ic->mid1 = 0; }
				if (ic->vt2 == freedVt) { ic->vt2 = 0; ic->mid2 = 0; }
				if (ic->vt3 == freedVt) { ic->vt3 = 0; ic->mid3 = 0; }
			}
		}
	}
}

HL_PRIM void HL_NAME(update_vec_ptr)(int which, vbyte *newPtr) {
	if (which == -1 && newPtr != NULL) {
		Avm2SljitBundle *b = (Avm2SljitBundle*)newPtr;
		int foundInList = 0;
		for (Avm2SljitBundle *cur = g_active_bundles_head; cur != NULL; cur = cur->nextBundle) {
			if (cur == b) { foundInList = 1; break; }
		}
		if (!foundInList)
			return;
		if (b->prevBundle != NULL)
			b->prevBundle->nextBundle = b->nextBundle;
		else
			g_active_bundles_head = b->nextBundle;
		if (b->nextBundle != NULL)
			b->nextBundle->prevBundle = b->prevBundle;
		b->prevBundle = NULL;
		b->nextBundle = NULL;
		b->isAlive = 0;

		for (int v = 1; v < MAX_VTABLES; v++) {
			if (g_vtable_bundles[v] == b) {
				g_vtable_bundles[v] = NULL;
				clear_freed_vtable_from_active_ics(v);
			}
			if (g_whole_vtable_bundles[v] == b) {
				g_whole_vtable_bundles[v] = NULL;
			}
		}
		for (Avm2SljitBundle *ob = g_active_bundles_head; ob != NULL; ob = ob->nextBundle) {
			if (!ob->methods) continue;
			for (int mi = 0; mi < ob->methodCount; mi++) {
				Avm2SljitMethodMeta *om = &ob->methods[mi];
				if (!om->wholeSites) continue;
				for (int si = 0; si < om->numWholeSites; si++) {
					WholeSiteMeta *ws = &om->wholeSites[si];
					for (int w = 0; w < 4; w++) {
						if (ws->callWays[w].bundle == b) {
							ws->callWays[w].guardKey = 0;
							ws->callWays[w].bundle = NULL;
						}
					}
				}
			}
		}
		if (b->pinnedObjs != NULL) {
			b->pinnedObjs = NULL;
			hl_remove_root(&b->pinnedObjs);
		}

		if (b->methods != NULL) {
			for (int i = 0; i < b->methodCount; i++) {
				Avm2SljitMethodMeta *m = &b->methods[i];
				if (m->fn != NULL) {
					g_live_sljit_code_bytes -= (int32_t)m->codeSize;
					if (g_live_sljit_code_bytes < 0)
						g_live_sljit_code_bytes = 0;
					sljit_free_code((void*)m->fn, NULL);
					m->fn = NULL;
				}
				if (m->ownedFloats != NULL) { free(m->ownedFloats); m->ownedFloats = NULL; }
				if (m->callSiteOffsets != NULL) { free(m->callSiteOffsets); m->callSiteOffsets = NULL; }
				if (m->callSiteCounts != NULL) { free(m->callSiteCounts); m->callSiteCounts = NULL; }
				if (m->callArgsFlat != NULL) { free(m->callArgsFlat); m->callArgsFlat = NULL; }
				if (m->callSiteObjIc != NULL) { free(m->callSiteObjIc); m->callSiteObjIc = NULL; }
				if (m->wholeSites != NULL) {
					for (int si = 0; si < m->numWholeSites; si++) {
						if (m->wholeSites[si].lateWays != NULL)
							free(m->wholeSites[si].lateWays);
					}
					free(m->wholeSites);
					m->wholeSites = NULL;
				}
			}
			free(b->methods);
			b->methods = NULL;
		}
		free(b);
		return;
	}
	if (tls_active_ctx != NULL) {
		if (which == 0) tls_active_ctx->vec0Ptr = (uint8_t*)newPtr;
		else if (which == 1) tls_active_ctx->vec1Ptr = (uint8_t*)newPtr;
		else if (which == 2) tls_active_ctx->domData = (uint8_t*)newPtr;
	}
}

HL_PRIM bool HL_NAME(calibrate_obj_hdr)(vdynamic *sampleObj, vbyte *hdrBytes) {
	if (!sampleObj || !hdrBytes) return false;
	g_swf_obj_hl_type = *(void**)sampleObj;
	for (int off = (int)sizeof(void*); off <= 2048; off += (int)sizeof(void*)) {
		if (*(void**)((uint8_t*)sampleObj + off) == (void*)hdrBytes) {
			g_obj_jithdr_off = off;
			return true;
		}
	}
	return false;
}

HL_PRIM void HL_NAME(fill_obj_hdr)(vbyte *hdrBytes, int vtableId, vbyte *tagsPtr, vbyte *numsPtr, varray *objsArr, int slotLen) {
	if (!hdrBytes) return;
	Avm2ObjJitHdr *h = (Avm2ObjJitHdr*)hdrBytes;
	h->vtableId  = vtableId;
	h->dirtyFlag = 0;
	h->slotTags  = (int32_t*)tagsPtr;
	h->slotNums  = (double*)numsPtr;
	h->slotObjs  = objsArr ? hl_aptr(objsArr, void*) : NULL;
	h->slotLen   = slotLen;
	h->wholeVtableId = vtableId;
}

HL_PRIM void HL_NAME(register_vtable_bundle)(int vtableId, vbyte *bundlePtr) {
	if (vtableId > 0 && vtableId < MAX_VTABLES) {
		g_vtable_bundles[vtableId] = (Avm2SljitBundle*)bundlePtr;
	}
}

HL_PRIM int HL_NAME(bundle_code_bytes)(vbyte *bundlePtr) {
	if (!bundlePtr) return (int)g_live_sljit_code_bytes;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	int total = 0;
	for (int i = 0; i < b->methodCount; i++) total += (int)b->methods[i].codeSize;
	return total;
}

HL_PRIM int HL_NAME(invoke_bundle)(
	vbyte *bundlePtr,
	int methodId,
	vbyte *slotTagsPtr,
	vbyte *slotNumsPtr,
	vbyte *vmStatePtr,
	vbyte *arenaNumsPtr,
	int argBase,
	vbyte *domDataPtr,
	vbyte *vec0Ptr,
	vbyte *vec1Ptr,
	vclosure *hostFn
) {
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitMethodMeta *m = &b->methods[methodId];

	/* Zero-malloc fast path at depth 0; isolated heap ctx on nested re-entrant host->JIT calls */
	int curTlsDepth = tls_sljit_depth;
	int isNested = (curTlsDepth >= TLS_CTX_STACK_CAP);
	Avm2SljitCtx *ctx = isNested ? (Avm2SljitCtx*)malloc(sizeof(Avm2SljitCtx)) : &tls_sljit_ctx_stack[curTlsDepth];
	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;
	ctx->bundle       = b;
	ctx->ri           = ctx->poolI;
	ctx->rf           = ctx->poolF;
	ctx->rp           = ctx->poolP;
	ctx->slotTags     = (int32_t*)slotTagsPtr;
	ctx->slotNums     = (double*)slotNumsPtr;
	ctx->slotObjs     = NULL;
	ctx->thisObj      = NULL;
	ctx->retObj       = NULL;
	ctx->wroteObjSlot = 0;
	ctx->vmState      = (uint8_t*)vmStatePtr;
	ctx->domData      = (uint8_t*)domDataPtr;
	ctx->vec0Ptr      = (uint8_t*)vec0Ptr;
	ctx->vec1Ptr      = (uint8_t*)vec1Ptr;
	ctx->hostClosure  = hostFn;

	if (m->numLocalIntRegs > 0)
		memset(ctx->ri, 0, (size_t)m->numLocalIntRegs * sizeof(int32_t));
	if (m->numLocalFloatRegs > 0)
		memset(ctx->rf, 0, (size_t)m->numLocalFloatRegs * sizeof(double));
	if (m->numPtrRegs > 0)
		memset(ctx->rp, 0, (size_t)m->numPtrRegs * sizeof(void*));

	const double *args = ((const double*)arenaNumsPtr) + argBase;
	int pI = 0, pF = 0;
	for (int k = 0; k < m->paramCount; k++) {
		int pk = m->paramKinds[k];
		if (pk == 3 /* JFloat */) {
			ctx->rf[pF++] = args[k];
		} else if (pk == 2 /* JInt */ || pk == 4 /* JBool */) {
			ctx->ri[pI++] = (int32_t)args[k];
		}
	}

	m->fn(ctx);
	tls_active_ctx = prevActive;
	tls_sljit_depth--;
	if (isNested) free(ctx);
	return m->retTag;
}

HL_PRIM int HL_NAME(invoke_bundle_obj)(
	vbyte *bundlePtr,
	int methodId,
	vdynamic *thisObj,
	vbyte *thisHdrPtr,
	vbyte *vmStatePtr,
	vbyte *arenaTagsPtr,
	vbyte *arenaNumsPtr,
	varray *arenaObjsArr,
	int argBase,
	varray *retObjBox,
	vbyte *domDataPtr,
	vbyte *vec0Ptr,
	vbyte *vec1Ptr,
	vclosure *hostFn
) {
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	Avm2ObjJitHdr *thisHdr = (Avm2ObjJitHdr*)thisHdrPtr;

	const int32_t *aTags = ((const int32_t*)arenaTagsPtr) + argBase;
	const double  *aNums = ((const double*)arenaNumsPtr) + argBase;
	void * const  *aObjs = (arenaObjsArr ? hl_aptr(arenaObjsArr, void*) : NULL) + argBase;

	/* Pre-validate & unbox arguments before touching TLS context so -1 deopt is instant & side-effect free */
	int curTlsDepth = tls_sljit_depth;
	int isNested = (curTlsDepth >= TLS_CTX_STACK_CAP);
	Avm2SljitCtx *ctx = isNested ? (Avm2SljitCtx*)malloc(sizeof(Avm2SljitCtx)) : &tls_sljit_ctx_stack[curTlsDepth];

	int pI = 0, pF = 0, pP = 0;
	for (int k = 0; k < m->paramCount; k++) {
		int pk  = m->paramKinds[k];
		int tag = aTags[k];
		if (pk == 3) { /* JFloat */
			if (tag == 4 || tag == 5 || tag == 3) ctx->poolF[pF++] = aNums[k];
			else if (tag == 1) ctx->poolF[pF++] = 0.0;
			else if (tag == 0 || tag == -1) ctx->poolF[pF++] = NAN;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 2) { /* JInt */
			if (tag == 4 || tag == 3) ctx->poolI[pI++] = (int32_t)aNums[k];
			else if (tag == 5) ctx->poolI[pI++] = helper_as3_f2i(aNums[k]);
			else if (tag == 1 || tag == 0 || tag == -1) ctx->poolI[pI++] = 0;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 4) { /* JBool */
			if (tag == 3 || tag == 4) ctx->poolI[pI++] = (aNums[k] != 0.0) ? 1 : 0;
			else if (tag == 5) ctx->poolI[pI++] = (aNums[k] != 0.0 && !isnan(aNums[k])) ? 1 : 0;
			else if (tag == 1 || tag == 0 || tag == -1) ctx->poolI[pI++] = 0;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 12) { /* JObj */
			if (tag == 1 || tag == 0 || tag == -1) {
				ctx->poolP[pP++] = NULL;
			} else if (tag == 6) {
				void *ptr = aObjs[k];
				int expVt = m->paramExpectedVt[k];
				if (expVt > 0 && ptr != NULL) {
					Avm2ObjJitHdr *ah = get_obj_jithdr(ptr);
					if (ah == NULL || ah->vtableId != expVt) {
						if (isNested) free(ctx);
						return -1;
					}
				}
				ctx->poolP[pP++] = ptr;
			} else {
				if (isNested) free(ctx);
				return -1;
			}
		}
	}

	for (int z = pI; z < m->numLocalIntRegs; z++) ctx->poolI[z] = 0;
	for (int z = pF; z < m->numLocalFloatRegs; z++) ctx->poolF[z] = 0.0;
	for (int z = pP; z < m->numPtrRegs; z++) ctx->poolP[z] = NULL;

	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;
	ctx->bundle       = b;
	ctx->ri           = ctx->poolI;
	ctx->rf           = ctx->poolF;
	ctx->rp           = ctx->poolP;
	ctx->thisObj      = thisObj;
	ctx->slotTags     = thisHdr->slotTags;
	ctx->slotNums     = thisHdr->slotNums;
	ctx->slotObjs     = thisHdr->slotObjs;
	ctx->retObj       = NULL;
	ctx->wroteObjSlot = 0;
	ctx->vmState      = (uint8_t*)vmStatePtr;
	ctx->domData      = (uint8_t*)domDataPtr;
	ctx->vec0Ptr      = (uint8_t*)vec0Ptr;
	ctx->vec1Ptr      = (uint8_t*)vec1Ptr;
	ctx->hostClosure  = hostFn;

	m->fn(ctx);
	*(int32_t*)(vmStatePtr + 32) = ctx->wroteObjSlot;

	int outTag = m->retTag;
	if (m->retKind == 12) {
		if (ctx->retObj != NULL) {
			if (retObjBox) hl_aptr(retObjBox, void*)[0] = ctx->retObj;
			outTag = 6; /* TAG_OBJ */
		} else {
			if (retObjBox) hl_aptr(retObjBox, void*)[0] = NULL;
			outTag = 1; /* TAG_NULL */
		}
	}

	tls_active_ctx = prevActive;
	tls_sljit_depth--;
	if (isNested) free(ctx);
	return outTag;
}

DEFINE_PRIM(_BYTES, arch_name, _NO_ARG);
DEFINE_PRIM(_VOID, update_vec_ptr, _I32 _BYTES);
DEFINE_PRIM(_BOOL, calibrate_obj_hdr, _DYN _BYTES);
DEFINE_PRIM(_VOID, fill_obj_hdr, _BYTES _I32 _BYTES _BYTES _ARR _I32);
DEFINE_PRIM(_VOID, register_vtable_bundle, _I32 _BYTES);
DEFINE_PRIM(_I32, bundle_code_bytes, _BYTES);
DEFINE_PRIM(_BYTES, alloc_bundle, _I32);
DEFINE_PRIM(_BOOL, compile_method, _BYTES _I32 _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _I32);
DEFINE_PRIM(_I32, invoke_bundle, _BYTES _I32 _BYTES _BYTES _BYTES _BYTES _I32 _BYTES _BYTES _BYTES _FUN(_F64, _I32 _I32 _F64 _F64));
DEFINE_PRIM(_I32, invoke_bundle_obj, _BYTES _I32 _DYN _BYTES _BYTES _BYTES _BYTES _ARR _I32 _ARR _BYTES _BYTES _BYTES _FUN(_F64, _I32 _I32 _F64 _F64));

HL_PRIM int HL_NAME(invoke_pic_fast)(
	vbyte *bundlePtr,
	int methodId,
	vdynamic *thisObj,
	vbyte *thisHdrPtr,
	vbyte *vmStatePtr,
	vbyte *arenaTagsPtr,
	vbyte *arenaNumsPtr,
	varray *arenaObjsArr,
	int arg0Idx,
	int arg1Idx,
	int dstIdx,
	int flags
) {
	Avm2ObjJitHdr *thisHdr = (Avm2ObjJitHdr*)thisHdrPtr;
	if (thisHdr == NULL || thisHdr->vtableId <= 0)
		return -1;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitMethodMeta *m = &b->methods[methodId];

	int32_t *aTags = (int32_t*)arenaTagsPtr;
	double  *aNums = (double*)arenaNumsPtr;
	void   **aObjs = arenaObjsArr ? hl_aptr(arenaObjsArr, void*) : NULL;

	int curTlsDepth = tls_sljit_depth;
	int isNested = (curTlsDepth >= TLS_CTX_STACK_CAP);
	Avm2SljitCtx *ctx = isNested ? (Avm2SljitCtx*)malloc(sizeof(Avm2SljitCtx)) : &tls_sljit_ctx_stack[curTlsDepth];

	int pI = 0, pF = 0, pP = 0;
	int pCount = m->paramCount;
	for (int k = 0; k < pCount; k++) {
		int idx = (arg1Idx == -1) ? (arg0Idx + k) : (k == 0 ? arg0Idx : arg1Idx);
		int pk  = m->paramKinds[k];
		int tag = aTags[idx];
		if (pk == 3) {
			if (tag == 4 || tag == 5 || tag == 3) ctx->poolF[pF++] = aNums[idx];
			else if (tag == 1) ctx->poolF[pF++] = 0.0;
			else if (tag == 0 || tag == -1) ctx->poolF[pF++] = NAN;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 2) {
			if (tag == 4 || tag == 3) ctx->poolI[pI++] = (int32_t)aNums[idx];
			else if (tag == 5) ctx->poolI[pI++] = helper_as3_f2i(aNums[idx]);
			else if (tag == 1 || tag == 0 || tag == -1) ctx->poolI[pI++] = 0;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 4) {
			if (tag == 3 || tag == 4) ctx->poolI[pI++] = (aNums[idx] != 0.0) ? 1 : 0;
			else if (tag == 5) ctx->poolI[pI++] = (aNums[idx] != 0.0 && !isnan(aNums[idx])) ? 1 : 0;
			else if (tag == 1 || tag == 0 || tag == -1) ctx->poolI[pI++] = 0;
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 12) {
			if (tag == 1 || tag == 0 || tag == -1) {
				ctx->poolP[pP++] = NULL;
			} else if (tag == 6) {
				void *ptr = aObjs[idx];
				int expVt = m->paramExpectedVt[k];
				if (expVt > 0 && ptr != NULL) {
					Avm2ObjJitHdr *ah = get_obj_jithdr(ptr);
					if (ah == NULL || ah->vtableId != expVt) {
						if (isNested) free(ctx);
						return -1;
					}
				}
				ctx->poolP[pP++] = ptr;
			} else {
				if (isNested) free(ctx);
				return -1;
			}
		}
	}

	for (int z = pI; z < m->numLocalIntRegs; z++) ctx->poolI[z] = 0;
	for (int z = pF; z < m->numLocalFloatRegs; z++) ctx->poolF[z] = 0.0;
	for (int z = pP; z < m->numPtrRegs; z++) ctx->poolP[z] = NULL;

	*(int32_t*)(vmStatePtr + 4) = (flags >> 8) & 0xFF;
	*(int32_t*)(vmStatePtr + 8) = 0;

	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;
	ctx->bundle       = b;
	ctx->ri           = ctx->poolI;
	ctx->rf           = ctx->poolF;
	ctx->rp           = ctx->poolP;
	ctx->thisObj      = thisObj;
	ctx->slotTags     = thisHdr->slotTags;
	ctx->slotNums     = thisHdr->slotNums;
	ctx->slotObjs     = thisHdr->slotObjs;
	ctx->retObj       = NULL;
	ctx->wroteObjSlot = 0;
	ctx->vmState      = (uint8_t*)vmStatePtr;
	ctx->domData      = NULL;
	ctx->vec0Ptr      = NULL;
	ctx->vec1Ptr      = NULL;
	ctx->hostClosure  = NULL;

	m->fn(ctx);

	tls_active_ctx = prevActive;
	tls_sljit_depth--;

	int32_t trap = *(int32_t*)(vmStatePtr + 8);
	if (trap != 0) {
		if (isNested) free(ctx);
		return 0x100 | (trap & 0xFF);
	}

	if ((flags & 1) != 0) {
		if (m->retKind == 12) {
			if (ctx->retObj != NULL) {
				aTags[dstIdx] = 6;
				aNums[dstIdx] = 0.0;
				aObjs[dstIdx] = ctx->retObj;
			} else {
				aTags[dstIdx] = 1;
				aNums[dstIdx] = 0.0;
				aObjs[dstIdx] = NULL;
			}
		} else if (m->retKind == 1) {
			aTags[dstIdx] = 0;
			aNums[dstIdx] = 0.0;
			aObjs[dstIdx] = NULL;
		} else {
			aTags[dstIdx] = m->retTag;
			aNums[dstIdx] = *(double*)(vmStatePtr + 16);
			aObjs[dstIdx] = NULL;
		}
	}

	int rc = (ctx->wroteObjSlot ? 2 : 0) | ((m->writesAnySlot || thisHdr->dirtyFlag) ? 4 : 0);
	if (isNested) free(ctx);
	return rc;
}

DEFINE_PRIM(_I32, invoke_pic_fast, _BYTES _I32 _DYN _BYTES _BYTES _BYTES _BYTES _ARR _I32 _I32 _I32 _I32);

#if defined(_MSC_VER) && !defined(__clang__)
#include <intrin.h>
static inline int avm2_ctz32(uint32_t x) { unsigned long idx = 0; _BitScanForward(&idx, x); return (int)idx; }
#else
static inline int avm2_ctz32(uint32_t x) { return __builtin_ctz(x); }
#endif

HL_PRIM int HL_NAME(invoke_closure_fast)(
	vbyte *bundlePtr,
	int methodId,
	vbyte *actHdrPtr,
	int actNumMask,
	vdynamic *outerObj,
	vbyte *outerHdrPtr,
	int outerNumMask,
	vbyte *vmStatePtr,
	vbyte *arenaTagsPtr,
	vbyte *arenaNumsPtr,
	int argBase,
	int nargs,
	int dstIdx
) {
	int32_t startGas = *(int32_t*)vmStatePtr;
	if (startGas < 64 || bundlePtr == NULL)
		return -1;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	int hasOuter = (outerObj != NULL) ? 1 : 0;
	int userParams = m->paramCount - hasOuter;
	if (nargs != userParams)
		return -1;

	Avm2ObjJitHdr *actHdr = (Avm2ObjJitHdr*)actHdrPtr;
	if (actNumMask != 0 || m->writesAnySlot) {
		if (actHdr == NULL || actHdr->slotTags == NULL || actHdr->slotNums == NULL)
			return -1;
		uint32_t mask = (uint32_t)actNumMask;
		while (mask != 0) {
			int s = avm2_ctz32(mask);
			if (s >= actHdr->slotLen) return -1;
			int t = actHdr->slotTags[s];
			if (t != 4 && t != 5) return -1;
			mask &= (mask - 1);
		}
	}

	Avm2ObjJitHdr *oHdr = (Avm2ObjJitHdr*)outerHdrPtr;
	if (hasOuter) {
		if (oHdr == NULL || oHdr->vtableId <= 0 || oHdr->vtableId != m->paramExpectedVt[userParams])
			return -1;
		uint32_t omask = (uint32_t)outerNumMask;
		while (omask != 0) {
			int s = avm2_ctz32(omask);
			if (s >= oHdr->slotLen) return -1;
			int t = oHdr->slotTags[s];
			if (t != 4 && t != 5) return -1;
			omask &= (omask - 1);
		}
	}

	int32_t *aTags = (int32_t*)arenaTagsPtr;
	double  *aNums = (double*)arenaNumsPtr;

	int curTlsDepth = tls_sljit_depth;
	int isNested = (curTlsDepth >= TLS_CTX_STACK_CAP);
	Avm2SljitCtx *ctx = isNested ? (Avm2SljitCtx*)malloc(sizeof(Avm2SljitCtx)) : &tls_sljit_ctx_stack[curTlsDepth];

	int pI = 0, pF = 0;
	for (int k = 0; k < userParams; k++) {
		int idx = argBase + k;
		int pk  = m->paramKinds[k];
		int tag = aTags[idx];
		if (pk == 2) {
			if (tag == 4) ctx->poolI[pI++] = (int32_t)aNums[idx];
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 3) {
			if (tag == 4 || tag == 5) ctx->poolF[pF++] = aNums[idx];
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 4) {
			if (tag == 3) ctx->poolI[pI++] = (aNums[idx] != 0.0) ? 1 : 0;
			else { if (isNested) free(ctx); return -1; }
		} else {
			if (isNested) free(ctx);
			return -1;
		}
	}

	int pP = 0;
	if (hasOuter) {
		ctx->poolP[pP++] = outerObj;
		oHdr->dirtyFlag = 0;
	}

	for (int z = pI; z < m->numLocalIntRegs; z++) ctx->poolI[z] = 0;
	for (int z = pF; z < m->numLocalFloatRegs; z++) ctx->poolF[z] = 0.0;
	for (int z = pP; z < m->numPtrRegs; z++) ctx->poolP[z] = NULL;

	*(int32_t*)(vmStatePtr + 8) = 0;

	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;
	ctx->bundle       = b;
	ctx->ri           = ctx->poolI;
	ctx->rf           = ctx->poolF;
	ctx->rp           = ctx->poolP;
	ctx->thisObj      = NULL;
	ctx->slotTags     = actHdr ? actHdr->slotTags : NULL;
	ctx->slotNums     = actHdr ? actHdr->slotNums : NULL;
	ctx->slotObjs     = actHdr ? actHdr->slotObjs : NULL;
	ctx->retObj       = NULL;
	ctx->wroteObjSlot = 0;
	ctx->vmState      = (uint8_t*)vmStatePtr;
	ctx->domData      = NULL;
	ctx->vec0Ptr      = NULL;
	ctx->vec1Ptr      = NULL;
	ctx->hostClosure  = NULL;

	m->fn(ctx);

	tls_active_ctx = prevActive;
	tls_sljit_depth--;

	int32_t trap = *(int32_t*)(vmStatePtr + 8);
	if (trap != 0) {
		if (isNested) free(ctx);
		return 0x100 | (trap & 0xFF);
	}

	int outTag = m->retTag;
	double outNum = (m->retKind == 1) ? 0.0 : *(double*)(vmStatePtr + 16);
	if (dstIdx >= 0) {
		aTags[dstIdx] = outTag;
		aNums[dstIdx] = outNum;
	}

	int rc = (outTag & 0xF) | (m->writesAnySlot ? 0x10 : 0) | ((hasOuter && oHdr->dirtyFlag) ? 0x20 : 0);
	if (isNested) free(ctx);
	return rc;
}

DEFINE_PRIM(_I32, invoke_closure_fast, _BYTES _I32 _BYTES _I32 _DYN _BYTES _I32 _BYTES _BYTES _BYTES _I32 _I32 _I32);


HL_PRIM bool HL_NAME(calibrate_closure_hdr)(vdynamic *sampleFn, vbyte *hdrBytes) {
	if (!sampleFn || !hdrBytes) return false;
	g_swf_fn_hl_type = *(void**)sampleFn;
	for (int off = (int)sizeof(void*); off <= 2048; off += (int)sizeof(void*)) {
		if (*(void**)((uint8_t*)sampleFn + off) == (void*)hdrBytes) {
			g_fn_fasthdr_off = off;
			return true;
		}
	}
	return false;
}

HL_PRIM void HL_NAME(fill_closure_hdr)(
	vbyte *hdrBytes,
	vbyte *bundlePtr,
	vbyte *actHdrPtr,
	vdynamic *outerObj,
	vbyte *outerHdrPtr,
	int actNumMask,
	int outerNumMask,
	int fastMode
) {
	if (!hdrBytes) return;
	Avm2ClosureFastHdr *h = (Avm2ClosureFastHdr*)hdrBytes;
	h->bundle       = (Avm2SljitBundle*)bundlePtr;
	h->actHdr       = (Avm2ObjJitHdr*)actHdrPtr;
	h->outerObj     = outerObj;
	h->outerHdr     = (Avm2ObjJitHdr*)outerHdrPtr;
	h->actNumMask   = actNumMask;
	h->outerNumMask = outerNumMask;
	h->valid        = (bundlePtr != NULL) ? 1 : 0;
	h->fastMode     = fastMode;
	h->dirtyFlags   = 0;
	h->_pad         = 0;
}

HL_PRIM int HL_NAME(invoke_activation_fast)(
	vbyte *bundlePtr,
	int methodId,
	vbyte *actHdrPtr,
	int actNumMask,
	vdynamic *outerObj,
	vbyte *outerHdrPtr,
	int outerNumMask,
	varray *fnObjsArr,
	int fnCount,
	vbyte *vmStatePtr,
	vbyte *arenaTagsPtr,
	vbyte *arenaNumsPtr,
	int argBase,
	int nargs
) {
	int32_t startGas = *(int32_t*)vmStatePtr;
	if (startGas < 128 || bundlePtr == NULL || actHdrPtr == NULL)
		return -1;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	int hasOuter = (outerObj != NULL) ? 1 : 0;
	int userParams = m->paramCount - fnCount - hasOuter;
	if (nargs != userParams)
		return -1;

	Avm2ObjJitHdr *actHdr = (Avm2ObjJitHdr*)actHdrPtr;
	if (actHdr->slotTags == NULL || actHdr->slotNums == NULL)
		return -1;

	Avm2ObjJitHdr *oHdr = (Avm2ObjJitHdr*)outerHdrPtr;
	if (hasOuter) {
		if (oHdr == NULL || oHdr->vtableId <= 0 || oHdr->vtableId != m->paramExpectedVt[userParams + fnCount])
			return -1;
		uint32_t omask = (uint32_t)outerNumMask;
		while (omask != 0) {
			int sl = avm2_ctz32_fast(omask);
			if (sl >= oHdr->slotLen) return -1;
			int tg = oHdr->slotTags[sl];
			if (tg != 4 && tg != 5) return -1;
			omask &= (omask - 1);
		}
	}

	int32_t *aTags = (int32_t*)arenaTagsPtr;
	double  *aNums = (double*)arenaNumsPtr;
	void   **fnPtrs = (fnObjsArr != NULL && fnCount > 0) ? hl_aptr(fnObjsArr, void*) : NULL;

	int curTlsDepth = tls_sljit_depth;
	int isNested = (curTlsDepth >= TLS_CTX_STACK_CAP);
	Avm2SljitCtx *ctx = isNested ? (Avm2SljitCtx*)malloc(sizeof(Avm2SljitCtx)) : &tls_sljit_ctx_stack[curTlsDepth];

	int pI = 0, pF = 0;
	for (int k = 0; k < userParams; k++) {
		int idx = argBase + k;
		int pk  = m->paramKinds[k];
		int tag = aTags[idx];
		if (pk == 2) {
			if (tag == 4) ctx->poolI[pI++] = (int32_t)aNums[idx];
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 3) {
			if (tag == 4 || tag == 5) ctx->poolF[pF++] = aNums[idx];
			else { if (isNested) free(ctx); return -1; }
		} else if (pk == 4) {
			if (tag == 3) ctx->poolI[pI++] = (aNums[idx] != 0.0) ? 1 : 0;
			else { if (isNested) free(ctx); return -1; }
		} else {
			if (isNested) free(ctx);
			return -1;
		}
	}

	int pP = 0;
	for (int c = 0; c < fnCount; c++) {
		ctx->poolP[pP++] = fnPtrs ? fnPtrs[c] : NULL;
	}
	if (hasOuter) {
		ctx->poolP[pP++] = outerObj;
		oHdr->dirtyFlag = 0;
	}

	for (int z = pI; z < m->numLocalIntRegs; z++) ctx->poolI[z] = 0;
	for (int z = pF; z < m->numLocalFloatRegs; z++) ctx->poolF[z] = 0.0;
	for (int z = pP; z < m->numPtrRegs; z++) ctx->poolP[z] = NULL;

	*(int32_t*)(vmStatePtr + 8) = 0;

	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;
	ctx->bundle       = b;
	ctx->ri           = ctx->poolI;
	ctx->rf           = ctx->poolF;
	ctx->rp           = ctx->poolP;
	ctx->thisObj      = NULL;
	ctx->slotTags     = actHdr->slotTags;
	ctx->slotNums     = actHdr->slotNums;
	ctx->slotObjs     = actHdr->slotObjs;
	ctx->retObj       = NULL;
	ctx->wroteObjSlot = 0;
	ctx->vmState      = (uint8_t*)vmStatePtr;
	ctx->domData      = NULL;
	ctx->vec0Ptr      = NULL;
	ctx->vec1Ptr      = NULL;
	ctx->hostClosure  = NULL;

	m->fn(ctx);

	tls_active_ctx = prevActive;
	tls_sljit_depth--;

	int32_t trap = *(int32_t*)(vmStatePtr + 8);
	if (trap != 0) {
		if (isNested) free(ctx);
		return 0x100 | (trap & 0xFF);
	}

	int outTag = m->retTag;
	int dirtyOut = (hasOuter && oHdr->dirtyFlag) ? 0x20 : 0;
	for (int c = 0; c < fnCount; c++) {
		Avm2ClosureFastHdr *ch = fnPtrs ? get_fn_fasthdr(fnPtrs[c]) : NULL;
		if (ch && (ch->dirtyFlags & 2)) dirtyOut = 0x20;
	}
	int rc = (outTag & 0xF) | 0x10 | dirtyOut;
	if (isNested) free(ctx);
	return rc;
}

DEFINE_PRIM(_BOOL, calibrate_closure_hdr, _DYN _BYTES);
DEFINE_PRIM(_VOID, fill_closure_hdr, _BYTES _BYTES _BYTES _DYN _BYTES _I32 _I32 _I32);
DEFINE_PRIM(_I32, invoke_activation_fast, _BYTES _I32 _BYTES _I32 _DYN _BYTES _I32 _ARR _I32 _BYTES _BYTES _BYTES _I32 _I32);

#include "avm2_whole_prims.h"
