/* =========================================================================
 * HashLink `jit.c`-style Whole-Method Native SLJIT Runtime & IC Engine
 * Included directly by `avm2_sljit.c` for single-TU `-O3` inlining.
 * ========================================================================= */

#ifndef AVM2_WHOLE_H
#define AVM2_WHOLE_H

enum {
	AVM2_TAG_UNSET     = 0,
	AVM2_TAG_UNDEFINED = 1,
	AVM2_TAG_NULL      = 2,
	AVM2_TAG_BOOL      = 3,
	AVM2_TAG_INT       = 4,
	AVM2_TAG_FLOAT     = 5,
	AVM2_TAG_OBJ       = 6
};

enum {
	AVM2_TYPE_ANY    = 0,
	AVM2_TYPE_OBJECT = 1,
	AVM2_TYPE_INT    = 2,
	AVM2_TYPE_UINT   = 3,
	AVM2_TYPE_NUMBER = 4,
	AVM2_TYPE_BOOL   = 5,
	AVM2_TYPE_STRING = 6,
	AVM2_TYPE_CUSTOM = 7
};

enum {
	WAY_NONE       = 0,
	WAY_FIXED_SLOT = 1,
	WAY_DYN_SHAPE  = 2,
	WAY_CLIP_PROP  = 3,
	WAY_REC_INLINE = 4,
	WAY_REC_EXT    = 5,
	WAY_GEOM_PROP  = 6
};

enum {
	WSLOW_PROP_GET       = 1,
	WSLOW_PROP_SET       = 2,
	WSLOW_LATE_GET       = 3,
	WSLOW_LATE_SET       = 4,
	WSLOW_LEX_GET        = 5,
	WSLOW_CALL_PROP      = 6,
	WSLOW_COERCE         = 7,
	WSLOW_DYN_OP         = 8,
	WSLOW_NEW_ARR_OR_OBJ = 9,
	WSLOW_THIS_SLOT      = 10
};

enum {
	WCOERCE_TO_INT32    = 1,
	WCOERCE_TO_UINT32   = 2,
	WCOERCE_TO_NUMBER   = 3,
	WCOERCE_S           = 4,
	WCOERCE_CONVERT_S   = 5,
	WCOERCE_IS_TYPE     = 6,
	WCOERCE_AS_TYPE     = 7,
	WCOERCE_COERCE_TYPE = 8
};

enum {
	WDYN_ADD      = 1,
	WDYN_LOOSE_EQ = 2,
	WDYN_CMP_LT   = 3,
	WDYN_CMP_LTE  = 4,
	WDYN_CMP_GT   = 5,
	WDYN_CMP_GTE  = 6
};

/* Calibrated HL runtime types & byte offsets */
static bool     g_whole_calibrated    = false;
static int      g_obj_icguard_off     = -1;
static int      g_obj_clipguard_off   = -1;
static int      g_obj_dirtygen_off    = -1;
static int      g_obj_clip_off        = -1;
static int      g_obj_uipeer_off      = -1;
static int      g_obj_shape_off       = -1;
static int      g_obj_dyntags_off     = -1;
static int      g_obj_dynnums_off     = -1;
static int      g_obj_dynobjs_off     = -1;
static int      g_obj_slottags_off    = -1;
static int      g_obj_slotnums_off    = -1;
static int      g_obj_slotobjs_off    = -1;
static int      g_obj_classinfo_off   = -1;
static int      g_obj_classname_off   = -1;
static int      g_obj_isstatic_off    = -1;
static int      g_obj_isevent_off     = -1;
static int      g_obj_runtime_off     = -1;
static int      g_obj_disposed_off    = -1;
static int      g_obj_accessors_off   = -1;
static int      g_obj_nameslots_off   = -1;
static int      g_obj_sceneparent_off = -1;
static int      g_obj_objid_off       = -1;

static hl_type *g_swf_ui_peer_hl_type = NULL;
static int      g_peer_owner_off      = -1;
static int      g_peer_kind_off       = -1;
static int      g_peer_usefast_off    = -1;
static int      g_peer_uidirty_off    = -1;
static int      g_peer_indirty_off    = -1;
static int      g_peer_uix_off        = -1;
static int      g_peer_uiy_off        = -1;
static int      g_peer_uiscalex_off   = -1;
static int      g_peer_uiscaley_off   = -1;
static int      g_peer_uirot_off      = -1;
static int      g_peer_uialpha_off    = -1;

static hl_type *g_swf_runtime_hl_type = NULL;
static int      g_runtime_host_off    = -1;
static int      g_runtime_global_off  = -1;
static int      g_runtime_uid_off     = -1;

static hl_type *g_swf_rec_hl_type     = NULL;
static int      g_rec_shape_off       = -1;
static int      g_rec_values_off      = -1;
static int      g_rec_isevent_off     = -1;
static int      g_rec_geomkind_off    = -1;
static int      g_rec_ctrlhost_off    = -1;
static int      g_rec_read_off        = -1;
static int      g_rec_write_off       = -1;
static int      g_rec_icid_off        = -1;
static int      g_rec_dirtygen_off    = -1;
static int      g_rec_meta_off        = -1;
static int      g_rec_gx_off          = -1;
static int      g_rec_gy_off          = -1;
static int      g_rec_gw_off          = -1;
static int      g_rec_gh_off          = -1;
static int      g_rec_stag_off[4]     = {-1, -1, -1, -1};
static int      g_rec_snum_off[4]     = {-1, -1, -1, -1};
static int      g_rec_sobj_off[4]     = {-1, -1, -1, -1};
static int      g_rec_exttags_off     = -1;
static int      g_rec_extnums_off     = -1;
static int      g_rec_extobjs_off     = -1;
static int32_t  g_rec_next_ic_seq     = 2000000;

static int      g_shape_id_off        = -1;
static int      g_shape_cnt_off       = -1;
static int      g_shape_names_off     = -1;
static int      g_shape_typeslot_off  = -1;
static int      g_shape_tkey_off      = -1;
static int      g_shape_tnext_off     = -1;

static hl_type *g_cls_hl_type         = NULL;
static int      g_cls_maxslot_off     = -1;
static int      g_cls_slotnames_off   = -1;
static int      g_cls_slotcodes_off   = -1;
static int      g_cls_hasgetters_off  = -1;
static int      g_cls_hassetters_off  = -1;
static int      g_cls_issealed_off    = -1;

static hl_type *g_hl_string_type      = NULL;
static int      g_str_bytes_off       = -1;
static int      g_str_len_off         = -1;

static int      g_clip_node_off       = -1;
static int      g_clip_curframe_off   = -1;
static int      g_clip_frames_off     = -1;
static int      g_clip_playing_off    = -1;
static int      g_clip_parent_off     = -1;
static int      g_clip_avm2peer_off   = -1;

static hl_type *g_mem_node_hl_type    = NULL;
static int      g_node_x_off          = -1;
static int      g_node_y_off          = -1;
static int      g_node_sx_off         = -1;
static int      g_node_sy_off         = -1;
static int      g_node_rot_off        = -1;
static int      g_node_alpha_off      = -1;
static int      g_node_vis_off        = -1;
static int      g_node_mat_off        = -1;
static int      g_hash_x              = 0;
static int      g_hash_y              = 0;

static hl_type *g_arr_dyn_type        = NULL;
static int      g_arr_dyn_inner_off   = -1;
static hl_type *g_arr_i32_type        = NULL;
static int      g_arr_i32_len_off     = -1;
static int      g_arr_i32_bytes_off   = -1;
static hl_type *g_arr_f64_type        = NULL;
static int      g_arr_f64_len_off     = -1;
static int      g_arr_f64_bytes_off   = -1;
static hl_type *g_arr_obj_type        = NULL;
static int      g_arr_obj_len_off     = -1;
static int      g_arr_obj_arr_off     = -1;

static hl_type *g_swf_vec_hl_type     = NULL;
static int      g_vec_isint_off       = -1;
static int      g_vec_isnum_off       = -1;
static int      g_vec_isuint_off      = -1;
static int      g_vec_intitems_off    = -1;
static int      g_vec_fltitems_off    = -1;
static int      g_vec_objitems_off    = -1;
static int      g_vec_dirty_off       = -1;
static int      g_vec_fixed_off       = -1;
static int      g_vec_fastkind_off    = -1;
static int      g_vec_typecode_off    = -1;

static hl_type *g_swf_dict_hl_type    = NULL;
static int      g_dict_keys_off       = -1;
static int      g_dict_vtags_off      = -1;
static int      g_dict_vnums_off      = -1;
static int      g_dict_vobjs_off      = -1;
static int      g_dict_cap_off        = -1;
static int      g_dict_mask_off       = -1;
static int      g_dict_slots_off      = -1;
static int      g_dict_kinds_off      = -1;
static int      g_dict_hashes_off     = -1;
static int      g_dict_dirtygen_off   = -1;

static void    *g_avm2_undef_obj      = NULL;
static hl_type *g_swf_xml_hl_type     = NULL;
static hl_type *g_swf_xmllist_hl_type = NULL;
static void    *g_typeof_strs[8]      = {NULL}; /* 0=undefined, 1=object, 2=boolean, 3=number, 4=string, 5=function, 6=xml, 7=empty "" */

static int find_hl_field_offset(vdynamic *sample, const char *name) {
	if (!sample || !sample->t || sample->t->kind != HOBJ) return -1;
	hl_runtime_obj *rt = hl_get_obj_rt(sample->t);
	int h = hl_hash_utf8(name);
	while (rt != NULL) {
		hl_field_lookup *f = hl_lookup_find(rt->lookup, rt->nlookup, h);
		if (f != NULL && f->field_index >= 0)
			return f->field_index;
		rt = rt->parent;
	}
	return -1;
}

static inline bool is_hl_string(void *ptr) {
	return ptr != NULL && *(hl_type**)ptr == g_hl_string_type;
}

static inline int32_t hl_str_len(void *strPtr) {
	return *(int32_t*)((uint8_t*)strPtr + g_str_len_off);
}

static inline const uint16_t* hl_str_ucs2(void *strPtr) {
	return *(const uint16_t**)((uint8_t*)strPtr + g_str_bytes_off);
}

static inline bool hl_str_equals(void *a, void *b) {
	if (a == b) return true;
	int32_t la = hl_str_len(a);
	int32_t lb = hl_str_len(b);
	if (la != lb) return false;
	if (la == 0) return true;
	return memcmp(hl_str_ucs2(a), hl_str_ucs2(b), (size_t)la * 2) == 0;
}

static inline bool way_key_matches_str(const WholePropWay *way, void *kObj) {
	if (way->inlineKeyLen < 0) return false;
	int32_t kLen = hl_str_len(kObj);
	if (kLen != (int32_t)way->inlineKeyLen) return false;
	if (kLen == 0) return true;
	return memcmp(hl_str_ucs2(kObj), way->inlineKeyChars, (size_t)kLen * 2) == 0;
}

static void* alloc_hl_string_ucs2(const uint16_t *chars, int32_t len) {
	if (len <= 0 && g_typeof_strs[7] != NULL)
		return g_typeof_strs[7];
	vbyte *buf = hl_alloc_bytes((len + 1) * 2);
	if (len > 0)
		memcpy(buf, chars, (size_t)len * 2);
	((uint16_t*)buf)[len] = 0;
	vdynamic *s = hl_alloc_obj(g_hl_string_type);
	*(vbyte**)((uint8_t*)s + g_str_bytes_off) = buf;
	*(int32_t*)((uint8_t*)s + g_str_len_off) = len;
	return s;
}

static void* int32_to_hl_string(int32_t v) {
	char tmp[16];
	int n = 0;
	uint32_t u;
	bool neg = false;
	if (v == 0) {
		uint16_t z = (uint16_t)'0';
		return alloc_hl_string_ucs2(&z, 1);
	}
	if (v < 0) {
		neg = true;
		u = (uint32_t)(-(int64_t)v);
	} else {
		u = (uint32_t)v;
	}
	while (u > 0) {
		tmp[n++] = (char)('0' + (u % 10));
		u /= 10;
	}
	if (neg) tmp[n++] = '-';
	uint16_t ucs[16];
	for (int i = 0; i < n; i++)
		ucs[i] = (uint16_t)(uint8_t)tmp[n - 1 - i];
	return alloc_hl_string_ucs2(ucs, n);
}

static inline int32_t get_swf_obj_guard(void *objPtr) {
	int32_t gk = *(int32_t*)((uint8_t*)objPtr + g_obj_icguard_off);
	if (gk > 0) return gk;
	return *(int32_t*)((uint8_t*)objPtr + g_obj_clipguard_off);
}

static inline bool rec_can_use_shape_fast(void *recPtr, int32_t *outShapeId) {
	uint8_t *p = (uint8_t*)recPtr;
	if (*(bool*)(p + g_rec_isevent_off)) return false;
	if (*(int32_t*)(p + g_rec_geomkind_off) != 0) return false;
	if (*(void**)(p + g_rec_values_off) != NULL) return false;
	if (*(void**)(p + g_rec_ctrlhost_off) != NULL) return false;
	if (*(void**)(p + g_rec_read_off) != NULL) return false;
	if (*(void**)(p + g_rec_write_off) != NULL) return false;
	void *sh = *(void**)(p + g_rec_shape_off);
	if (sh == NULL) return false;
	int32_t sid = *(int32_t*)((uint8_t*)sh + g_shape_id_off);
	/* Record shape guards must stay below geometry guards at 0x68000000. */
	if (sid < 0 || sid >= 0x08000000) return false;
	*outShapeId = sid;
	return true;
}

static inline void bump_obj_dirty_c(Avm2SljitCtx *ctx, void *objPtr) {
	int32_t *dc = (int32_t*)(ctx->vmState + 32);
	int32_t next = ++(*dc);
	*(int32_t*)((uint8_t*)objPtr + g_obj_dirtygen_off) = next;
}

static inline void bump_rec_dirty_c(Avm2SljitCtx *ctx, void *recPtr) {
	int32_t *dc = (int32_t*)(ctx->vmState + 32);
	int32_t next = ++(*dc);
	*(int32_t*)((uint8_t*)recPtr + g_rec_dirtygen_off) = next;
}

/* Once the Haxe path has queued a DisplayObject transform, subsequent writes
 * can update the same unboxed peer state without crossing the callback bridge.
 * The queued peer is already rooted by dirtyTransforms and will be flushed by
 * the normal UI tick. All offsets and runtime types come from calibration. */
static inline bool write_queued_ui_peer_prop_fast(
	Avm2SljitCtx *ctx,
	void *objPtr,
	int code,
	int tag,
	double num
) {
	if (ctx == NULL || objPtr == NULL || code < 1 || code > 6 ||
	    g_swf_ui_peer_hl_type == NULL || g_swf_runtime_hl_type == NULL ||
	    g_obj_uipeer_off < 0 || g_obj_runtime_off < 0 || g_obj_clip_off < 0 ||
	    g_obj_classinfo_off < 0 || g_obj_isstatic_off < 0 || g_obj_disposed_off < 0 ||
	    g_obj_accessors_off < 0 || g_obj_nameslots_off < 0)
		return false;
	if (*(hl_type**)objPtr != (hl_type*)g_swf_obj_hl_type)
		return false;
	if (*(void**)((uint8_t*)objPtr + g_obj_clip_off) != NULL ||
	    *(void**)((uint8_t*)objPtr + g_obj_classinfo_off) != NULL ||
	    *(bool*)((uint8_t*)objPtr + g_obj_isstatic_off) ||
	    *(bool*)((uint8_t*)objPtr + g_obj_disposed_off) ||
	    *(bool*)((uint8_t*)objPtr + g_obj_accessors_off) ||
	    *(void**)((uint8_t*)objPtr + g_obj_nameslots_off) != NULL)
		return false;

	void *runtime = *(void**)((uint8_t*)objPtr + g_obj_runtime_off);
	if (runtime == NULL || *(hl_type**)runtime != (hl_type*)g_swf_runtime_hl_type ||
	    *(void**)((uint8_t*)runtime + g_runtime_host_off) != NULL ||
	    *(void**)((uint8_t*)runtime + g_runtime_global_off) == objPtr ||
	    *(int32_t*)((uint8_t*)runtime + g_runtime_uid_off) != *(int32_t*)(ctx->vmState + 96))
		return false;

	void *peer = *(void**)((uint8_t*)objPtr + g_obj_uipeer_off);
	if (peer == NULL || *(hl_type**)peer != (hl_type*)g_swf_ui_peer_hl_type ||
	    *(void**)((uint8_t*)peer + g_peer_owner_off) != objPtr ||
	    (*(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 1 &&
	     *(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 2 &&
	     *(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 3 &&
	     *(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 5 &&
	     *(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 7 &&
	     *(int32_t*)((uint8_t*)peer + g_peer_kind_off) != 11) ||
	    !*(bool*)((uint8_t*)peer + g_peer_usefast_off) ||
	    !*(bool*)((uint8_t*)peer + g_peer_uidirty_off) ||
	    !*(bool*)((uint8_t*)peer + g_peer_indirty_off))
		return false;

	if (tag == AVM2_TAG_INT)
		num = (double)(int32_t)num;
	else if (tag != AVM2_TAG_FLOAT)
		return false;

	if (!isnan(num)) {
		switch (code) {
			case 1: *(double*)((uint8_t*)peer + g_peer_uix_off) = num; break;
			case 2: *(double*)((uint8_t*)peer + g_peer_uiy_off) = num; break;
			case 3: *(double*)((uint8_t*)peer + g_peer_uiscalex_off) = num; break;
			case 4: *(double*)((uint8_t*)peer + g_peer_uiscaley_off) = num; break;
			case 5: *(double*)((uint8_t*)peer + g_peer_uirot_off) = num; break;
			case 6: *(double*)((uint8_t*)peer + g_peer_uialpha_off) = num < 0.0 ? 0.0 : (num > 1.0 ? 1.0 : num); break;
			default: return false;
		}
	}
	bump_obj_dirty_c(ctx, objPtr);
	return true;
}

/* Synchronize active shadow frames into shared metadata buffers & invoke Haxe wholeSlowFn */
static sljit_sw call_whole_slow_host(
	Avm2SljitCtx *ctx,
	int op,
	int methodId,
	int siteIdx,
	int extra,
	int pc,
	int refund
) {
	vclosure *cl = ctx->wholeSlowFn;
	if (cl == NULL) {
		*(int32_t*)(ctx->vmState + 0) += refund;
		*(int32_t*)(ctx->vmState + 8) = 4;
		*(int32_t*)(ctx->vmState + 12) = pc;
		return 4;
	}
	int fc = ctx->cDepth;
	ctx->cFrames[fc - 1].curPc = pc;
	*(int32_t*)(ctx->vmState + 76) = fc;
	int32_t *sMeta = (int32_t*)ctx->shadowMetaPtr;
	void **sIo = ctx->slowIoObjs;
	if (sMeta != NULL && sIo != NULL) {
		for (int i = 0; i < fc; i++) {
			sIo[128 + i] = ctx->cFrames[i].receiver;
			sMeta[i * 3 + 0] = ctx->cFrames[i].unitIndex;
			sMeta[i * 3 + 1] = ctx->cFrames[i].methodIndex;
			sMeta[i * 3 + 2] = ctx->cFrames[i].curPc;
		}
	}
	/* Also expose current bundle ptr temporarily via ctx->activeWholeSiteBundle */
	ctx->activeWholeMethodId = methodId;
	int packedMid = ((ctx->bundle != NULL ? ctx->bundle->wholeBundleUid : 0) << 12) | (methodId & 0xFFF);
	int rc;
	if (cl->hasValue) {
		rc = ((int(*)(vdynamic*, int, int, int, int))cl->fun)((vdynamic*)cl->value, op, packedMid, siteIdx, extra);
	} else {
		rc = ((int(*)(int, int, int, int))cl->fun)(op, packedMid, siteIdx, extra);
	}
	if (rc != 0) {
		*(int32_t*)(ctx->vmState + 0) += refund;
		*(int32_t*)(ctx->vmState + 8) = rc;
		*(int32_t*)(ctx->vmState + 12) = pc;
		return rc;
	}
	return 0;
}

static inline void unbox_hl_dynamic_to_val(void *elem, int32_t *outTag, double *outNum, void **outObj) {
	if (elem == NULL) {
		*outTag = AVM2_TAG_NULL;
		*outNum = 0.0;
		*outObj = NULL;
		return;
	}
	if (elem == g_avm2_undef_obj) {
		*outTag = AVM2_TAG_UNDEFINED;
		*outNum = 0.0;
		*outObj = NULL;
		return;
	}
	hl_type *t = *(hl_type**)elem;
	switch (t->kind) {
		case HI32:
		case HUI8:
		case HUI16:
			*outTag = AVM2_TAG_INT;
			*outNum = (double)((vdynamic*)elem)->v.i;
			*outObj = NULL;
			return;
		case HF64:
			*outTag = AVM2_TAG_FLOAT;
			*outNum = ((vdynamic*)elem)->v.d;
			*outObj = NULL;
			return;
		case HF32:
			*outTag = AVM2_TAG_FLOAT;
			*outNum = (double)((vdynamic*)elem)->v.f;
			*outObj = NULL;
			return;
		case HBOOL:
			*outTag = AVM2_TAG_BOOL;
			*outNum = ((vdynamic*)elem)->v.b ? 1.0 : 0.0;
			*outObj = NULL;
			return;
		default:
			*outTag = AVM2_TAG_OBJ;
			*outNum = 0.0;
			*outObj = elem;
			return;
	}
}

/* =========================================================================
 * Unboxing & Coercion Helpers
 * ========================================================================= */

static sljit_sw SLJIT_FUNC helper_unbox_i(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw srcV, sljit_sw packedPcRefund) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstI     = (int)(packedMethodAndDst & 0xFFFF);
	int pc       = (int)(packedPcRefund & 0xFFFF);
	int refund   = (int)((packedPcRefund >> 16) & 0xFFFF);
	int tag      = ctx->rvTag[srcV];
	double num   = ctx->rvNum[srcV];
	if (tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) {
		ctx->ri[dstI] = (int32_t)num;
		return 0;
	}
	if (tag == AVM2_TAG_FLOAT) {
		ctx->ri[dstI] = helper_as3_f2i(num);
		return 0;
	}
	if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) {
		ctx->ri[dstI] = 0;
		return 0;
	}
	*(int32_t*)(ctx->vmState + 48) = tag;
	*(double*)(ctx->vmState + 56)  = num;
	ctx->slowIoObjs[1]             = ctx->rvObj[srcV];
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_INT32, pc, refund);
	if (tr != 0) return tr;
	ctx->ri[dstI] = (int32_t)(*(double*)(ctx->vmState + 56));
	return 0;
}

static sljit_sw SLJIT_FUNC helper_unbox_u(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw srcV, sljit_sw packedPcRefund) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstF     = (int)(packedMethodAndDst & 0xFFFF);
	int pc       = (int)(packedPcRefund & 0xFFFF);
	int refund   = (int)((packedPcRefund >> 16) & 0xFFFF);
	int tag      = ctx->rvTag[srcV];
	double num   = ctx->rvNum[srcV];
	if (tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) {
		uint32_t u = (uint32_t)(int32_t)num;
		ctx->rf[dstF] = (double)u;
		return 0;
	}
	if (tag == AVM2_TAG_FLOAT) {
		uint32_t u = (uint32_t)helper_as3_f2i(num);
		ctx->rf[dstF] = (double)u;
		return 0;
	}
	if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) {
		ctx->rf[dstF] = 0.0;
		return 0;
	}
	*(int32_t*)(ctx->vmState + 48) = tag;
	*(double*)(ctx->vmState + 56)  = num;
	ctx->slowIoObjs[1]             = ctx->rvObj[srcV];
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_UINT32, pc, refund);
	if (tr != 0) return tr;
	ctx->rf[dstF] = *(double*)(ctx->vmState + 56);
	return 0;
}

static sljit_sw SLJIT_FUNC helper_unbox_f(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw srcV, sljit_sw packedPcRefund) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstF     = (int)(packedMethodAndDst & 0xFFFF);
	int pc       = (int)(packedPcRefund & 0xFFFF);
	int refund   = (int)((packedPcRefund >> 16) & 0xFFFF);
	int tag      = ctx->rvTag[srcV];
	double num   = ctx->rvNum[srcV];
	if (tag == AVM2_TAG_FLOAT || tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) {
		ctx->rf[dstF] = num;
		return 0;
	}
	if (tag == AVM2_TAG_NULL) {
		ctx->rf[dstF] = 0.0;
		return 0;
	}
	if (tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) {
		ctx->rf[dstF] = NAN;
		return 0;
	}
	*(int32_t*)(ctx->vmState + 48) = tag;
	*(double*)(ctx->vmState + 56)  = num;
	ctx->slowIoObjs[1]             = ctx->rvObj[srcV];
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_NUMBER, pc, refund);
	if (tr != 0) return tr;
	ctx->rf[dstF] = *(double*)(ctx->vmState + 56);
	return 0;
}

static sljit_s32 SLJIT_FUNC helper_unbox_b(Avm2SljitCtx *ctx, sljit_sw srcV) {
	int tag = ctx->rvTag[srcV];
	double num = ctx->rvNum[srcV];
	switch (tag) {
		case AVM2_TAG_BOOL:
		case AVM2_TAG_INT:
			return num != 0.0 ? 1 : 0;
		case AVM2_TAG_FLOAT:
			return (num != 0.0 && !isnan(num)) ? 1 : 0;
		case AVM2_TAG_NULL:
		case AVM2_TAG_UNDEFINED:
		case AVM2_TAG_UNSET:
			return 0;
		default: {
			void *o = ctx->rvObj[srcV];
			if (o == NULL || o == g_avm2_undef_obj) return 0;
			if (is_hl_string(o)) return hl_str_len(o) != 0 ? 1 : 0;
			return 1;
		}
	}
}

static void* SLJIT_FUNC helper_unbox_o(Avm2SljitCtx *ctx, sljit_sw srcV) {
	int tag = ctx->rvTag[srcV];
	if (tag == AVM2_TAG_OBJ) return ctx->rvObj[srcV];
	if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) return NULL;
	if (tag == AVM2_TAG_INT) {
		vdynamic *d = hl_alloc_dynamic(&hlt_i32);
		d->v.i = (int32_t)ctx->rvNum[srcV];
		return d;
	}
	if (tag == AVM2_TAG_FLOAT) {
		vdynamic *d = hl_alloc_dynamic(&hlt_f64);
		d->v.d = ctx->rvNum[srcV];
		return d;
	}
	if (tag == AVM2_TAG_BOOL) {
		return hl_alloc_dynbool(ctx->rvNum[srcV] != 0.0);
	}
	return NULL;
}

static sljit_sw SLJIT_FUNC helper_coerce_s(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw srcV, sljit_sw packedPcRefundAndMode) {
	int methodId  = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstP      = (int)(packedMethodAndDst & 0xFFFF);
	int isConvert = (int)((packedPcRefundAndMode >> 30) & 1);
	int pc        = (int)(packedPcRefundAndMode & 0x7FFF);
	int refund    = (int)((packedPcRefundAndMode >> 15) & 0x7FFF);
	int tag       = ctx->rvTag[srcV];
	if (!isConvert && (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET)) {
		ctx->rp[dstP] = NULL;
		return 0;
	}
	if (tag == AVM2_TAG_OBJ) {
		void *o = ctx->rvObj[srcV];
		if (o == NULL && !isConvert) {
			ctx->rp[dstP] = NULL;
			return 0;
		}
		if (is_hl_string(o)) {
			ctx->rp[dstP] = o;
			return 0;
		}
	}
	if (tag == AVM2_TAG_INT) {
		ctx->rp[dstP] = int32_to_hl_string((int32_t)ctx->rvNum[srcV]);
		return 0;
	}
	*(int32_t*)(ctx->vmState + 48) = tag;
	*(double*)(ctx->vmState + 56)  = ctx->rvNum[srcV];
	ctx->slowIoObjs[1]             = ctx->rvObj[srcV];
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, isConvert ? WCOERCE_CONVERT_S : WCOERCE_S, pc, refund);
	if (tr != 0) return tr;
	int outTag = *(int32_t*)(ctx->vmState + 48);
	ctx->rp[dstP] = (outTag == AVM2_TAG_OBJ) ? ctx->slowIoObjs[0] : NULL;
	return 0;
}

static void* SLJIT_FUNC helper_typeof_s(Avm2SljitCtx *ctx, sljit_sw srcV) {
	int tag = ctx->rvTag[srcV];
	switch (tag) {
		case AVM2_TAG_UNDEFINED:
		case AVM2_TAG_UNSET:
			return g_typeof_strs[0]; /* "undefined" */
		case AVM2_TAG_NULL:
			return g_typeof_strs[1]; /* "object" */
		case AVM2_TAG_BOOL:
			return g_typeof_strs[2]; /* "boolean" */
		case AVM2_TAG_INT:
		case AVM2_TAG_FLOAT:
			return g_typeof_strs[3]; /* "number" */
		default: {
			void *o = ctx->rvObj[srcV];
			if (o == NULL) return g_typeof_strs[1];
			if (o == g_avm2_undef_obj) return g_typeof_strs[0];
			hl_type *t = *(hl_type**)o;
			if (t == g_hl_string_type) return g_typeof_strs[4]; /* "string" */
			if (t == (hl_type*)g_swf_fn_hl_type || t->kind == HFUN) return g_typeof_strs[5]; /* "function" */
			if (t == g_swf_xml_hl_type || t == g_swf_xmllist_hl_type) return g_typeof_strs[6]; /* "xml" */
			return g_typeof_strs[1]; /* "object" */
		}
	}
}

static sljit_sw SLJIT_FUNC helper_type_op(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw srcV, sljit_sw packedSiteAndOp) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstReg   = (int)(packedMethodAndDst & 0xFFFF);
	int siteIdx  = (int)(packedSiteAndOp & 0xFFFF);
	int coerceOp = (int)((packedSiteAndOp >> 16) & 0xFF); /* WCOERCE_IS_TYPE / AS_TYPE / COERCE_TYPE */
	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	/* Match the VM's exact qualified name test only. The target is pinned
	 * with this method. Never cache object pointers, shape IDs or unqualified
	 * aliases across domains. Subtyping and mismatches need the slow path. */
	if ((site->flags & 128) && g_obj_classname_off >= 0 && ctx->rvTag[srcV] == AVM2_TAG_OBJ) {
		void *obj = ctx->rvObj[srcV];
		if (obj && *(hl_type**)obj == g_swf_obj_hl_type && !*(bool*)((uint8_t*)obj + g_obj_isstatic_off)) {
			void *name = *(void**)((uint8_t*)obj + g_obj_classname_off);
			if (name && site->nameStrObj && hl_str_equals(name, site->nameStrObj)) {
				if (coerceOp == WCOERCE_IS_TYPE) {
					ctx->ri[dstReg] = 1;
				} else {
					ctx->rvTag[dstReg] = AVM2_TAG_OBJ;
					ctx->rvNum[dstReg] = 0.0;
					ctx->rvObj[dstReg] = obj;
				}
				return 0;
			}
		}
	}

	*(int32_t*)(ctx->vmState + 48) = ctx->rvTag[srcV];
	*(double*)(ctx->vmState + 56)  = ctx->rvNum[srcV];
	ctx->slowIoObjs[1]             = ctx->rvObj[srcV];
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, siteIdx, coerceOp, site->pc, site->refund);
	if (tr != 0) return tr;
	if (coerceOp == WCOERCE_IS_TYPE) {
		ctx->ri[dstReg] = (*(double*)(ctx->vmState + 56) != 0.0) ? 1 : 0;
	} else {
		int ot = *(int32_t*)(ctx->vmState + 48);
		ctx->rvTag[dstReg] = ot;
		ctx->rvNum[dstReg] = *(double*)(ctx->vmState + 56);
		ctx->rvObj[dstReg] = ot == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	}
	return 0;
}

/* =========================================================================
 * `this` Fixed Slot Slow Helpers (`ROP_GET_SLOT_V` / `ROP_SET_SLOT_V`)
 * ========================================================================= */

static sljit_sw SLJIT_FUNC helper_this_slot_get(Avm2SljitCtx *ctx, sljit_sw packedMethodAndDst, sljit_sw slotId, sljit_sw packedPcRefund) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	int pc       = (int)(packedPcRefund & 0xFFFF);
	int refund   = (int)((packedPcRefund >> 16) & 0xFFFF);
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_THIS_SLOT, methodId, (int)slotId, 0, pc, refund);
	if (tr != 0) return tr;
	int ot = *(int32_t*)(ctx->vmState + 48);
	ctx->rvTag[dstV] = ot;
	ctx->rvNum[dstV] = *(double*)(ctx->vmState + 56);
	ctx->rvObj[dstV] = ot == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	return 0;
}

static bool write_fixed_slot_fast(
	Avm2SljitCtx *ctx,
	void *targetObj,
	Avm2ObjJitHdr *hdr,
	int slotId,
	int slotType,
	int expectedVt,
	int tag,
	double num,
	void *obj
) {
	if (hdr == NULL || (unsigned)slotId >= (unsigned)hdr->slotLen) return false;
	switch (slotType) {
		case AVM2_TYPE_ANY:
			if (hdr->slotTags[slotId] == AVM2_TAG_OBJ || tag == AVM2_TAG_OBJ)
				*(int32_t*)(ctx->vmState + 40) = 1;
			hdr->slotTags[slotId] = tag;
			hdr->slotNums[slotId] = num;
			hdr->slotObjs[slotId] = tag == AVM2_TAG_OBJ ? obj : NULL;
			break;
		case AVM2_TYPE_INT: {
			int32_t iv;
			if (tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) iv = (int32_t)num;
			else if (tag == AVM2_TAG_FLOAT) iv = helper_as3_f2i(num);
			else if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) iv = 0;
			else return false;
			hdr->slotTags[slotId] = AVM2_TAG_INT;
			hdr->slotNums[slotId] = (double)iv;
			hdr->slotObjs[slotId] = NULL;
			break;
		}
		case AVM2_TYPE_NUMBER: {
			double fv;
			if (tag == AVM2_TAG_FLOAT || tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) fv = num;
			else if (tag == AVM2_TAG_NULL) fv = 0.0;
			else if (tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) fv = NAN;
			else return false;
			hdr->slotTags[slotId] = AVM2_TAG_FLOAT;
			hdr->slotNums[slotId] = fv;
			hdr->slotObjs[slotId] = NULL;
			break;
		}
		case AVM2_TYPE_BOOL: {
			int bv;
			if (tag == AVM2_TAG_BOOL || tag == AVM2_TAG_INT) bv = (num != 0.0) ? 1 : 0;
			else if (tag == AVM2_TAG_FLOAT) bv = (num != 0.0 && !isnan(num)) ? 1 : 0;
			else if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) bv = 0;
			else if (tag == AVM2_TAG_OBJ) {
				if (obj == NULL || obj == g_avm2_undef_obj) bv = 0;
				else if (is_hl_string(obj)) bv = hl_str_len(obj) != 0 ? 1 : 0;
				else bv = 1;
			} else return false;
			hdr->slotTags[slotId] = AVM2_TAG_BOOL;
			hdr->slotNums[slotId] = bv ? 1.0 : 0.0;
			hdr->slotObjs[slotId] = NULL;
			break;
		}
		case AVM2_TYPE_UINT: {
			uint32_t uv;
			if (tag == AVM2_TAG_INT || tag == AVM2_TAG_BOOL) uv = (uint32_t)(int32_t)num;
			else if (tag == AVM2_TAG_FLOAT) uv = (uint32_t)helper_as3_f2i(num);
			else if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) uv = 0;
			else return false;
			hdr->slotTags[slotId] = AVM2_TAG_FLOAT;
			hdr->slotNums[slotId] = (double)uv;
			hdr->slotObjs[slotId] = NULL;
			break;
		}
		case AVM2_TYPE_OBJECT:
			*(int32_t*)(ctx->vmState + 40) = 1;
			if (tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) {
				hdr->slotTags[slotId] = AVM2_TAG_NULL;
				hdr->slotNums[slotId] = 0.0;
				hdr->slotObjs[slotId] = NULL;
			} else {
				hdr->slotTags[slotId] = tag;
				hdr->slotNums[slotId] = num;
				hdr->slotObjs[slotId] = tag == AVM2_TAG_OBJ ? obj : NULL;
			}
			break;
		case AVM2_TYPE_STRING:
			if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET) {
				hdr->slotTags[slotId] = AVM2_TAG_NULL;
				hdr->slotNums[slotId] = 0.0;
				hdr->slotObjs[slotId] = NULL;
			} else if (tag == AVM2_TAG_OBJ && is_hl_string(obj)) {
				*(int32_t*)(ctx->vmState + 40) = 1;
				hdr->slotTags[slotId] = AVM2_TAG_OBJ;
				hdr->slotNums[slotId] = 0.0;
				hdr->slotObjs[slotId] = obj;
			} else if (tag == AVM2_TAG_INT) {
				*(int32_t*)(ctx->vmState + 40) = 1;
				hdr->slotTags[slotId] = AVM2_TAG_OBJ;
				hdr->slotNums[slotId] = 0.0;
				hdr->slotObjs[slotId] = int32_to_hl_string((int32_t)num);
			} else {
				return false;
			}
			break;
		default: /* AVM2_TYPE_CUSTOM */
			if (tag == AVM2_TAG_NULL || tag == AVM2_TAG_UNDEFINED || tag == AVM2_TAG_UNSET || (tag == AVM2_TAG_OBJ && obj == NULL)) {
				*(int32_t*)(ctx->vmState + 40) = 1;
				hdr->slotTags[slotId] = AVM2_TAG_NULL;
				hdr->slotNums[slotId] = 0.0;
				hdr->slotObjs[slotId] = NULL;
			} else if (tag == AVM2_TAG_OBJ && expectedVt > 0) {
				Avm2ObjJitHdr *vh = get_obj_jithdr(obj);
				if (vh != NULL && vh->wholeVtableId == expectedVt) {
					*(int32_t*)(ctx->vmState + 40) = 1;
					hdr->slotTags[slotId] = AVM2_TAG_OBJ;
					hdr->slotNums[slotId] = 0.0;
					hdr->slotObjs[slotId] = obj;
				} else {
					return false;
				}
			} else {
				return false;
			}
			break;
	}
	hdr->dirtyFlag = 1;
	bump_obj_dirty_c(ctx, targetObj);
	return true;
}

static sljit_sw SLJIT_FUNC helper_this_slot_set(Avm2SljitCtx *ctx, sljit_sw packedMethodAndSlot, sljit_sw srcV, sljit_sw packedTypeAndPc) {
	int methodId = (int)((packedMethodAndSlot >> 16) & 0xFFFF);
	int slotId   = (int)(packedMethodAndSlot & 0xFFFF);
	int slotType = (int)((packedTypeAndPc >> 28) & 0xF);
	int watched  = (int)((packedTypeAndPc >> 27) & 1);
	int siteIdx  = (int)(packedTypeAndPc & 0x07FFFFFF);
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	int pc       = site->pc;
	int refund   = site->refund;
	int tag      = ctx->rvTag[srcV];
	double num   = ctx->rvNum[srcV];
	void *obj    = ctx->rvObj[srcV];
	void *thisObj = ctx->thisObj;
	if (!watched && thisObj != NULL) {
		int32_t hh = *(int32_t*)(ctx->vmState + 28);
		if (hh == 0 || (hh == 3 && *(void**)((uint8_t*)thisObj + g_obj_clip_off) != ctx->slowIoObjs[63])) {
			Avm2ObjJitHdr *hdr = get_obj_jithdr(thisObj);
			if (write_fixed_slot_fast(ctx, thisObj, hdr, slotId, slotType, 0, tag, num, obj))
				return 0;
		}
	}
	*(int32_t*)(ctx->vmState + 48) = tag;
	*(double*)(ctx->vmState + 56)  = num;
	ctx->slowIoObjs[1]             = obj;
	return call_whole_slow_host(ctx, WSLOW_THIS_SLOT, methodId, slotId, 1, pc, refund);
}

/* =========================================================================
 * MovieClip Display Fast Access (`MemoryDisplayNode`)
 * ========================================================================= */

static inline bool read_clip_prop_fast(void *objPtr, int code, int32_t *outTag, double *outNum, void **outObj) {
	void *clip = *(void**)((uint8_t*)objPtr + g_obj_clip_off);
	if (clip == NULL) return false;
	if (code == 8) { /* CPROP_CURFRAME */
		*outTag = AVM2_TAG_INT;
		*outNum = (double)(*(int32_t*)((uint8_t*)clip + g_clip_curframe_off) + 1);
		*outObj = NULL;
		return true;
	}
	if (code == 9) { /* CPROP_TOTFRAMES */
		void *framesObj = *(void**)((uint8_t*)clip + g_clip_frames_off);
		if (framesObj == NULL) return false;
		*outTag = AVM2_TAG_INT;
		*outNum = (double)(*(int32_t*)((uint8_t*)framesObj + g_arr_obj_len_off));
		*outObj = NULL;
		return true;
	}
	if (code == 11) { /* CPROP_ISPLAYING */
		*outTag = AVM2_TAG_BOOL;
		*outNum = (*(bool*)((uint8_t*)clip + g_clip_playing_off)) ? 1.0 : 0.0;
		*outObj = NULL;
		return true;
	}
	if (code == 14) { /* CPROP_PARENT */
		void *pClip = *(void**)((uint8_t*)clip + g_clip_parent_off);
		if (pClip != NULL) {
			void *pPeer = *(void**)((uint8_t*)pClip + g_clip_avm2peer_off);
			if (pPeer != NULL && *(hl_type**)pPeer == g_swf_obj_hl_type &&
			    *(void**)((uint8_t*)pPeer + g_obj_runtime_off) == *(void**)((uint8_t*)objPtr + g_obj_runtime_off) &&
			    !(*(bool*)((uint8_t*)pPeer + g_obj_disposed_off))) {
				*outTag = AVM2_TAG_OBJ;
				*outNum = 0.0;
				*outObj = pPeer;
				return true;
			}
			return false;
		}
		if (*(void**)((uint8_t*)objPtr + g_obj_uipeer_off) == NULL &&
		    *(void**)((uint8_t*)objPtr + g_obj_sceneparent_off) == NULL) {
			*outTag = AVM2_TAG_NULL;
			*outNum = 0.0;
			*outObj = NULL;
			return true;
		}
		return false;
	}
	if (code == 15) { /* CPROP_ROOT */
		if (*(void**)((uint8_t*)objPtr + g_obj_uipeer_off) != NULL) return false;
		void *rClip = clip;
		while (1) {
			void *nextP = *(void**)((uint8_t*)rClip + g_clip_parent_off);
			if (nextP == NULL) break;
			rClip = nextP;
		}
		void *rPeer = *(void**)((uint8_t*)rClip + g_clip_avm2peer_off);
		if (rPeer != NULL && *(hl_type**)rPeer == g_swf_obj_hl_type &&
		    *(void**)((uint8_t*)rPeer + g_obj_runtime_off) == *(void**)((uint8_t*)objPtr + g_obj_runtime_off) &&
		    !(*(bool*)((uint8_t*)rPeer + g_obj_disposed_off))) {
			*outTag = AVM2_TAG_OBJ;
			*outNum = 0.0;
			*outObj = rPeer;
			return true;
		}
		return false;
	}
	vdynamic *nodeVirt = *(vdynamic**)((uint8_t*)clip + g_clip_node_off);
	if (nodeVirt == NULL) return false;
	vdynamic *realNode = (nodeVirt->t->kind == HVIRTUAL) ? ((vvirtual*)nodeVirt)->value : nodeVirt;
	if (realNode == NULL || realNode->t != g_mem_node_hl_type) return false;
	uint8_t *np = (uint8_t*)realNode;
	*outObj = NULL;
	switch (code) {
		case 1: { /* CPROP_X */
			vdynamic *mat = *(vdynamic**)(np + g_node_mat_off);
			double lx = mat != NULL ? hl_dyn_getd(mat, g_hash_x) : 0.0;
			*outTag = AVM2_TAG_FLOAT;
			*outNum = *(double*)(np + g_node_x_off) + lx;
			return true;
		}
		case 2: { /* CPROP_Y */
			vdynamic *mat = *(vdynamic**)(np + g_node_mat_off);
			double ly = mat != NULL ? hl_dyn_getd(mat, g_hash_y) : 0.0;
			*outTag = AVM2_TAG_FLOAT;
			*outNum = *(double*)(np + g_node_y_off) + ly;
			return true;
		}
		case 3: *outTag = AVM2_TAG_FLOAT; *outNum = *(double*)(np + g_node_sx_off); return true;
		case 4: *outTag = AVM2_TAG_FLOAT; *outNum = *(double*)(np + g_node_sy_off); return true;
		case 5: *outTag = AVM2_TAG_FLOAT; *outNum = *(double*)(np + g_node_rot_off) * (180.0 / 3.14159265358979323846); return true;
		case 6: *outTag = AVM2_TAG_FLOAT; *outNum = *(double*)(np + g_node_alpha_off); return true;
		case 7: *outTag = AVM2_TAG_BOOL;  *outNum = (*(bool*)(np + g_node_vis_off)) ? 1.0 : 0.0; return true;
		default: return false;
	}
}

static inline bool write_clip_prop_fast(Avm2SljitCtx *ctx, void *objPtr, int code, int tag, double num) {
	void *clip = *(void**)((uint8_t*)objPtr + g_obj_clip_off);
	if (clip == NULL) return false;
	vdynamic *nodeVirt = *(vdynamic**)((uint8_t*)clip + g_clip_node_off);
	if (nodeVirt == NULL) return false;
	vdynamic *realNode = (nodeVirt->t->kind == HVIRTUAL) ? ((vvirtual*)nodeVirt)->value : nodeVirt;
	if (realNode == NULL || realNode->t != g_mem_node_hl_type) return false;
	uint8_t *np = (uint8_t*)realNode;
	if (code == 7) { /* CPROP_VISIBLE */
		bump_obj_dirty_c(ctx, objPtr);
		*(bool*)(np + g_node_vis_off) = (tag == AVM2_TAG_BOOL && num != 0.0);
		return true;
	}
	if (tag != AVM2_TAG_INT && (tag != AVM2_TAG_FLOAT || isnan(num)))
		return false;
	switch (code) {
		case 1: {
			vdynamic *mat = *(vdynamic**)(np + g_node_mat_off);
			double lx = mat != NULL ? hl_dyn_getd(mat, g_hash_x) : 0.0;
			bump_obj_dirty_c(ctx, objPtr);
			*(double*)(np + g_node_x_off) = num - lx;
			return true;
		}
		case 2: {
			vdynamic *mat = *(vdynamic**)(np + g_node_mat_off);
			double ly = mat != NULL ? hl_dyn_getd(mat, g_hash_y) : 0.0;
			bump_obj_dirty_c(ctx, objPtr);
			*(double*)(np + g_node_y_off) = num - ly;
			return true;
		}
		case 3: bump_obj_dirty_c(ctx, objPtr); *(double*)(np + g_node_sx_off) = num; return true;
		case 4: bump_obj_dirty_c(ctx, objPtr); *(double*)(np + g_node_sy_off) = num; return true;
		case 5: bump_obj_dirty_c(ctx, objPtr); *(double*)(np + g_node_rot_off) = num * (3.14159265358979323846 / 180.0); return true;
		case 6: bump_obj_dirty_c(ctx, objPtr); *(double*)(np + g_node_alpha_off) = num; return true;
		default: return false;
	}
}

/* =========================================================================
 * C-Side 2-Way Polymorphic Property Read/Write (`ROP_PROP_GET_*` / `ROP_PROP_SET_*`)
 * ========================================================================= */

static inline bool exec_prop_read_way(
	Avm2SljitCtx *ctx,
	void *recvPtr,
	const WholePropWay *way,
	int32_t *outTag,
	double *outNum,
	void **outObj
) {
	switch (way->kind) {
		case WAY_FIXED_SLOT: {
			Avm2ObjJitHdr *hdr = get_obj_jithdr(recvPtr);
			if (hdr == NULL || (unsigned)way->slotOrCode >= (unsigned)hdr->slotLen) return false;
			int t = hdr->slotTags[way->slotOrCode];
			if (t == AVM2_TAG_UNSET) return false;
			if ((way->flags & 1) && t == AVM2_TAG_NULL) return false;
			*outTag = t;
			*outNum = hdr->slotNums[way->slotOrCode];
			*outObj = t == AVM2_TAG_OBJ ? hdr->slotObjs[way->slotOrCode] : NULL;
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_DYN_SHAPE: {
			Avm2ObjJitHdr *hdr = get_obj_jithdr(recvPtr);
			int sl = way->slotOrCode;
			if (hdr != NULL && (unsigned)sl < (unsigned)hdr->dynLen && hdr->dynTags != NULL && hdr->dynNums != NULL) {
				int t = hdr->dynTags[sl];
				*outTag = (t == AVM2_TAG_UNSET) ? AVM2_TAG_UNDEFINED : t;
				*outNum = hdr->dynNums[sl];
				*outObj = (t == AVM2_TAG_OBJ && hdr->dynObjs != NULL) ? hdr->dynObjs[sl] : NULL;
				ctx->wholeFieldHits++;
				return true;
			}
			uint8_t *op = (uint8_t*)recvPtr;
			void *dtObj = *(void**)(op + g_obj_dyntags_off);
			void *dnObj = *(void**)(op + g_obj_dynnums_off);
			if (!dtObj || !dnObj || *(hl_type**)dtObj != g_arr_i32_type || *(hl_type**)dnObj != g_arr_f64_type) return false;
			int32_t len = *(int32_t*)((uint8_t*)dtObj + g_arr_i32_len_off);
			if ((unsigned)sl >= (unsigned)len) return false;
			int t = (*(int32_t**)((uint8_t*)dtObj + g_arr_i32_bytes_off))[sl];
			*outTag = (t == AVM2_TAG_UNSET) ? AVM2_TAG_UNDEFINED : t;
			*outNum = (*(double**)((uint8_t*)dnObj + g_arr_f64_bytes_off))[sl];
			if (t == AVM2_TAG_OBJ) {
				void *doArr = *(void**)(op + g_obj_dynobjs_off);
				if (doArr != NULL && *(hl_type**)doArr == g_arr_dyn_type)
					doArr = *(void**)((uint8_t*)doArr + g_arr_dyn_inner_off);
				if (!doArr || *(hl_type**)doArr != g_arr_obj_type) return false;
				int32_t oLen = *(int32_t*)((uint8_t*)doArr + g_arr_obj_len_off);
				if ((unsigned)sl >= (unsigned)oLen) return false;
				varray *va = *(varray**)((uint8_t*)doArr + g_arr_obj_arr_off);
				*outObj = hl_aptr(va, void*)[sl];
			} else {
				*outObj = NULL;
			}
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_CLIP_PROP: {
			if (read_clip_prop_fast(recvPtr, way->slotOrCode, outTag, outNum, outObj)) {
				ctx->wholeFieldHits++;
				return true;
			}
			return false;
		}
		case WAY_REC_INLINE: {
			int sl = way->slotOrCode;
			uint8_t *rp = (uint8_t*)recvPtr;
			int t = *(int32_t*)(rp + g_rec_stag_off[sl]);
			*outTag = t;
			*outNum = *(double*)(rp + g_rec_snum_off[sl]);
			*outObj = t == AVM2_TAG_OBJ ? *(void**)(rp + g_rec_sobj_off[sl]) : NULL;
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_REC_EXT: {
			int ei = way->slotOrCode - 4;
			uint8_t *rp = (uint8_t*)recvPtr;
			void *etObj = *(void**)(rp + g_rec_exttags_off);
			void *enObj = *(void**)(rp + g_rec_extnums_off);
			void *eoObj = *(void**)(rp + g_rec_extobjs_off);
			if (!etObj || !enObj || !eoObj) return false;
			/* extTags/Nums are ArrayI32/ArrayF64 directly; extObjs is ArrayDyn wrapping ArrayObj */
			int32_t len = *(int32_t*)((uint8_t*)etObj + g_arr_i32_len_off);
			if ((unsigned)ei >= (unsigned)len) return false;
			int32_t *tPtr = *(int32_t**)((uint8_t*)etObj + g_arr_i32_bytes_off);
			double  *nPtr = *(double**)((uint8_t*)enObj + g_arr_f64_bytes_off);
			int t = tPtr[ei];
			*outTag = t;
			*outNum = nPtr[ei];
			if (t == AVM2_TAG_OBJ) {
				void *ao = *(void**)((uint8_t*)eoObj + g_arr_dyn_inner_off);
				if (!ao || *(hl_type**)ao != g_arr_obj_type) return false;
				varray *va = *(varray**)((uint8_t*)ao + g_arr_obj_arr_off);
				*outObj = hl_aptr(va, void*)[ei];
			} else {
				*outObj = NULL;
			}
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_GEOM_PROP: {
			uint8_t *rp = (uint8_t*)recvPtr;
			*outTag = AVM2_TAG_FLOAT;
			*outObj = NULL;
			switch (way->slotOrCode) {
				case 1: *outNum = *(double*)(rp + g_rec_gx_off); break;
				case 2: *outNum = *(double*)(rp + g_rec_gy_off); break;
				case 3: *outNum = *(double*)(rp + g_rec_gw_off); break;
				case 4: *outNum = *(double*)(rp + g_rec_gh_off); break;
				default: return false;
			}
			ctx->wholeFieldHits++;
			return true;
		}
		default:
			return false;
	}
}

static inline bool exec_prop_write_way(
	Avm2SljitCtx *ctx,
	void *recvPtr,
	const WholePropWay *way,
	int valTag,
	double valNum,
	void *valObj
) {
	int32_t hasHost = *(int32_t*)(ctx->vmState + 28);
	if (hasHost != 0 && hasHost != 3 && !(way->flags & 2)) {
		/* Site property is watched by host or unfiltered clip host */
		return false;
	}
	switch (way->kind) {
		case WAY_FIXED_SLOT: {
			void *clip = *(void**)((uint8_t*)recvPtr + g_obj_clip_off);
			if (hasHost != 0 && (clip == ctx->slowIoObjs[63] || (clip != NULL && hasHost != 2 && hasHost != 3)))
				return false;
			Avm2ObjJitHdr *hdr = get_obj_jithdr(recvPtr);
			return write_fixed_slot_fast(ctx, recvPtr, hdr, way->slotOrCode, way->slotType, way->expectedVt, valTag, valNum, valObj);
		}
		case WAY_DYN_SHAPE: {
			void *clip = *(void**)((uint8_t*)recvPtr + g_obj_clip_off);
			if (hasHost != 0 && (clip == ctx->slowIoObjs[63] || (clip != NULL && hasHost != 2 && hasHost != 3)))
				return false;
			Avm2ObjJitHdr *hdr = get_obj_jithdr(recvPtr);
			int sl = way->slotOrCode;
			if (hdr != NULL && (unsigned)sl < (unsigned)hdr->dynLen && hdr->dynTags != NULL && hdr->dynNums != NULL && (valTag != AVM2_TAG_OBJ || hdr->dynObjs != NULL)) {
				if (hdr->dynTags[sl] == AVM2_TAG_OBJ || valTag == AVM2_TAG_OBJ)
					*(int32_t*)(ctx->vmState + 40) = 1;
				hdr->dynTags[sl] = valTag;
				hdr->dynNums[sl] = valNum;
				if (hdr->dynObjs != NULL)
					hdr->dynObjs[sl] = valTag == AVM2_TAG_OBJ ? valObj : NULL;
				hdr->dirtyFlag = 1;
				bump_obj_dirty_c(ctx, recvPtr);
				ctx->wholeFieldHits++;
				return true;
			}
			uint8_t *op = (uint8_t*)recvPtr;
			void *dtObj = *(void**)(op + g_obj_dyntags_off);
			void *dnObj = *(void**)(op + g_obj_dynnums_off);
			if (!dtObj || !dnObj || *(hl_type**)dtObj != g_arr_i32_type || *(hl_type**)dnObj != g_arr_f64_type) return false;
			int32_t len = *(int32_t*)((uint8_t*)dtObj + g_arr_i32_len_off);
			if ((unsigned)sl >= (unsigned)len) return false;
			int32_t *tPtr = *(int32_t**)((uint8_t*)dtObj + g_arr_i32_bytes_off);
			double  *nPtr = *(double**)((uint8_t*)dnObj + g_arr_f64_bytes_off);
			void *doArr = *(void**)(op + g_obj_dynobjs_off);
			if (doArr != NULL && *(hl_type**)doArr == g_arr_dyn_type)
				doArr = *(void**)((uint8_t*)doArr + g_arr_dyn_inner_off);
			bool hasObjArr = doArr != NULL && *(hl_type**)doArr == g_arr_obj_type && (unsigned)sl < (unsigned)(*(int32_t*)((uint8_t*)doArr + g_arr_obj_len_off));
			if (valTag == AVM2_TAG_OBJ && !hasObjArr) return false;
			if (tPtr[sl] == AVM2_TAG_OBJ || valTag == AVM2_TAG_OBJ)
				*(int32_t*)(ctx->vmState + 40) = 1;
			tPtr[sl] = valTag;
			nPtr[sl] = valNum;
			if (hasObjArr) {
				varray *va = *(varray**)((uint8_t*)doArr + g_arr_obj_arr_off);
				hl_aptr(va, void*)[sl] = valTag == AVM2_TAG_OBJ ? valObj : NULL;
			}
			if (hdr != NULL) hdr->dirtyFlag = 1;
			bump_obj_dirty_c(ctx, recvPtr);
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_CLIP_PROP: {
			void *clip = *(void**)((uint8_t*)recvPtr + g_obj_clip_off);
			if (hasHost != 0 && (clip == ctx->slowIoObjs[63] || (hasHost != 2 && hasHost != 3)))
				return false;
			return write_clip_prop_fast(ctx, recvPtr, way->slotOrCode, valTag, valNum);
		}
		case WAY_REC_INLINE: {
			int sl = way->slotOrCode;
			uint8_t *rp = (uint8_t*)recvPtr;
			if (*(int32_t*)(rp + g_rec_stag_off[sl]) == AVM2_TAG_OBJ || valTag == AVM2_TAG_OBJ)
				*(int32_t*)(ctx->vmState + 40) = 1;
			*(int32_t*)(rp + g_rec_stag_off[sl]) = valTag;
			*(double*)(rp + g_rec_snum_off[sl])  = valNum;
			*(void**)(rp + g_rec_sobj_off[sl])   = valTag == AVM2_TAG_OBJ ? valObj : NULL;
			bump_rec_dirty_c(ctx, recvPtr);
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_REC_EXT: {
			int ei = way->slotOrCode - 4;
			uint8_t *rp = (uint8_t*)recvPtr;
			void *etObj = *(void**)(rp + g_rec_exttags_off);
			void *enObj = *(void**)(rp + g_rec_extnums_off);
			void *eoObj = *(void**)(rp + g_rec_extobjs_off);
			if (!etObj || !enObj || !eoObj) return false;
			int32_t len = *(int32_t*)((uint8_t*)etObj + g_arr_i32_len_off);
			if ((unsigned)ei >= (unsigned)len) return false;
			void *ao = (*(hl_type**)eoObj == g_arr_dyn_type) ? *(void**)((uint8_t*)eoObj + g_arr_dyn_inner_off) : eoObj;
			bool hasObjArr = ao != NULL && *(hl_type**)ao == g_arr_obj_type && (unsigned)ei < (unsigned)(*(int32_t*)((uint8_t*)ao + g_arr_obj_len_off));
			if (valTag == AVM2_TAG_OBJ && !hasObjArr) return false;
			int32_t *tPtr = *(int32_t**)((uint8_t*)etObj + g_arr_i32_bytes_off);
			double  *nPtr = *(double**)((uint8_t*)enObj + g_arr_f64_bytes_off);
			if (tPtr[ei] == AVM2_TAG_OBJ || valTag == AVM2_TAG_OBJ)
				*(int32_t*)(ctx->vmState + 40) = 1;
			tPtr[ei] = valTag;
			nPtr[ei] = valNum;
			if (hasObjArr) {
				varray *va = *(varray**)((uint8_t*)ao + g_arr_obj_arr_off);
				hl_aptr(va, void*)[ei] = valTag == AVM2_TAG_OBJ ? valObj : NULL;
			}
			bump_rec_dirty_c(ctx, recvPtr);
			ctx->wholeFieldHits++;
			return true;
		}
		case WAY_GEOM_PROP: {
			double fv;
			if (valTag == AVM2_TAG_FLOAT || valTag == AVM2_TAG_INT || valTag == AVM2_TAG_BOOL) fv = valNum;
			else if (valTag == AVM2_TAG_NULL) fv = 0.0;
			else if (valTag == AVM2_TAG_UNDEFINED || valTag == AVM2_TAG_UNSET) fv = NAN;
			else return false;
			uint8_t *rp = (uint8_t*)recvPtr;
			switch (way->slotOrCode) {
				case 1: *(double*)(rp + g_rec_gx_off) = fv; return true;
				case 2: *(double*)(rp + g_rec_gy_off) = fv; return true;
				case 3: *(double*)(rp + g_rec_gw_off) = fv; return true;
				case 4: *(double*)(rp + g_rec_gh_off) = fv; return true;
				default: return false;
			}
		}
		default:
			return false;
	}
}


/* =========================================================================
 * Native C Polymorphic Dynamic String-Key Direct Lookup & 16-Way Micro-Cache
 * Eliminates C->Haxe WSLOW_LATE_GET / WSLOW_LATE_SET boundary crossings on
 * `tbl[randomKey]` for both `SwfAvm2Record` and `SwfAvm2Object`.
 * ========================================================================= */

static inline bool unwrap_hl_array_obj_c(void *arrPtr, int32_t *outLen, void ***outElems) {
	if (arrPtr == NULL) return false;
	if (*(hl_type**)arrPtr == g_arr_dyn_type) {
		arrPtr = *(void**)((uint8_t*)arrPtr + g_arr_dyn_inner_off);
		if (arrPtr == NULL) return false;
	}
	if (*(hl_type**)arrPtr != g_arr_obj_type) return false;
	int32_t len = *(int32_t*)((uint8_t*)arrPtr + g_arr_obj_len_off);
	varray *va = *(varray**)((uint8_t*)arrPtr + g_arr_obj_arr_off);
	if (va == NULL && len > 0) return false;
	*outLen = len;
	*outElems = va != NULL ? hl_aptr(va, void*) : NULL;
	return true;
}

static inline bool c_str_eq_ascii(void *kObj, const char *lit, int32_t litLen) {
	if (hl_str_len(kObj) != litLen) return false;
	const uint16_t *kc = hl_str_ucs2(kObj);
	for (int32_t i = 0; i < litLen; i++) {
		if (kc[i] != (uint16_t)(uint8_t)lit[i]) return false;
	}
	return true;
}

static inline bool is_rec_builtin_method_name(void *kObj) {
	int32_t len = hl_str_len(kObj);
	switch (len) {
		case 7:  return c_str_eq_ascii(kObj, "valueOf", 7);
		case 8:  return c_str_eq_ascii(kObj, "toString", 8);
		case 13: return c_str_eq_ascii(kObj, "isPrototypeOf", 13) || c_str_eq_ascii(kObj, "getStackTrace", 13);
		case 14: return c_str_eq_ascii(kObj, "hasOwnProperty", 14);
		case 20: return c_str_eq_ascii(kObj, "propertyIsEnumerable", 20);
		case 23: return c_str_eq_ascii(kObj, "setPropertyIsEnumerable", 23);
		default: return false;
	}
}

static inline bool is_clip_intercepted_write_name(void *kObj) {
	int32_t len = hl_str_len(kObj);
	if (len <= 0 || len > 9) return false;
	uint16_t c0 = hl_str_ucs2(kObj)[0];
	switch (c0) {
		case 'x': return len == 1;
		case 'y': return len == 1;
		case 'a': return c_str_eq_ascii(kObj, "alpha", 5);
		case 'b': return c_str_eq_ascii(kObj, "blendMode", 9);
		case 'f': return c_str_eq_ascii(kObj, "filters", 7);
		case 'r': return c_str_eq_ascii(kObj, "rotation", 8);
		case 's': return c_str_eq_ascii(kObj, "scaleX", 6) || c_str_eq_ascii(kObj, "scaleY", 6);
		case 'v': return c_str_eq_ascii(kObj, "visible", 7);
		default:  return false;
	}
}

static inline bool rec_has_active_geom_type_c(uint8_t *rp, void *shapeObj) {
	int32_t ts = *(int32_t*)((uint8_t*)shapeObj + g_shape_typeslot_off);
	if (ts < 0) return false;
	int32_t t = AVM2_TAG_UNDEFINED;
	void *o = NULL;
	if (ts < 4) {
		t = *(int32_t*)(rp + g_rec_stag_off[ts]);
		if (t == AVM2_TAG_OBJ) o = *(void**)(rp + g_rec_sobj_off[ts]);
	} else {
		int ei = ts - 4;
		void *etObj = *(void**)(rp + g_rec_exttags_off);
		void *eoObj = *(void**)(rp + g_rec_extobjs_off);
		if (!etObj || !eoObj) return false;
		if ((unsigned)ei >= (unsigned)(*(int32_t*)((uint8_t*)etObj + g_arr_i32_len_off))) return false;
		t = (*(int32_t**)((uint8_t*)etObj + g_arr_i32_bytes_off))[ei];
		if (t == AVM2_TAG_OBJ) {
			int32_t oLen = 0;
			void **oElems = NULL;
			if (unwrap_hl_array_obj_c(eoObj, &oLen, &oElems) && (unsigned)ei < (unsigned)oLen && oElems != NULL)
				o = oElems[ei];
		}
	}
	if (t != AVM2_TAG_OBJ || !is_hl_string(o)) return false;
	int32_t len = hl_str_len(o);
	if (len < 5 || len > 14) return false;
	uint16_t c0 = hl_str_ucs2(o)[0];
	return (c0 == 'P' || c0 == 'R' || c0 == 'M' || c0 == 'V' || c0 == 'C' || c0 == 'S');
}

static inline int32_t c_shape_find_slot(void *shapeObj, void *kObj) {
	if (shapeObj == NULL) return -1;
	int32_t cnt = *(int32_t*)((uint8_t*)shapeObj + g_shape_cnt_off);
	if (cnt <= 0) return -1;
	int32_t arrLen = 0;
	void **names = NULL;
	if (!unwrap_hl_array_obj_c(*(void**)((uint8_t*)shapeObj + g_shape_names_off), &arrLen, &names) || names == NULL)
		return -1;
	if (cnt > arrLen) cnt = arrLen;
	int32_t kLen = hl_str_len(kObj);
	const uint16_t *kChars = hl_str_ucs2(kObj);
	uint16_t kFirst = kLen > 0 ? kChars[0] : 0;
	for (int32_t i = 0; i < cnt; i++) {
		void *cand = names[i];
		if (cand == kObj) return i;
		if (cand != NULL && hl_str_len(cand) == kLen) {
			if (kLen == 0) return i;
			const uint16_t *cChars = hl_str_ucs2(cand);
			if (cChars[0] == kFirst && (kLen == 1 || memcmp(cChars + 1, kChars + 1, (size_t)(kLen - 1) * 2) == 0))
				return i;
		}
	}
	return -1;
}

static inline int32_t c_cls_find_fixed_slot(void *clsObj, void *kObj, int32_t *outTypeCode) {
	if (clsObj == NULL || *(hl_type**)clsObj != g_cls_hl_type) return -1;
	int32_t maxSid = *(int32_t*)((uint8_t*)clsObj + g_cls_maxslot_off);
	if (maxSid <= 0) return -1;
	int32_t arrLen = 0;
	void **names = NULL;
	if (!unwrap_hl_array_obj_c(*(void**)((uint8_t*)clsObj + g_cls_slotnames_off), &arrLen, &names) || names == NULL)
		return -1;
	if (maxSid >= arrLen) maxSid = arrLen - 1;
	int32_t kLen = hl_str_len(kObj);
	const uint16_t *kChars = hl_str_ucs2(kObj);
	uint16_t kFirst = kLen > 0 ? kChars[0] : 0;
	for (int32_t sid = 1; sid <= maxSid; sid++) {
		void *cand = names[sid];
		if (cand == NULL) continue;
		bool match = (cand == kObj);
		if (!match && hl_str_len(cand) == kLen) {
			if (kLen == 0) match = true;
			else {
				const uint16_t *cChars = hl_str_ucs2(cand);
				match = (cChars[0] == kFirst && (kLen == 1 || memcmp(cChars + 1, kChars + 1, (size_t)(kLen - 1) * 2) == 0));
			}
		}
		if (match) {
			void *codesObj = *(void**)((uint8_t*)clsObj + g_cls_slotcodes_off);
			int32_t tc = AVM2_TYPE_ANY;
			if (codesObj != NULL && *(hl_type**)codesObj == g_arr_i32_type) {
				int32_t cLen = *(int32_t*)((uint8_t*)codesObj + g_arr_i32_len_off);
				if (sid < cLen)
					tc = (*(int32_t**)((uint8_t*)codesObj + g_arr_i32_bytes_off))[sid];
			}
			*outTypeCode = tc;
			return sid;
		}
	}
	return -1;
}

static inline uint32_t hash_late_way_c(int32_t gk, void *kObj) {
	int32_t kLen = hl_str_len(kObj);
	const uint16_t *kc = hl_str_ucs2(kObj);
	uint32_t h = (uint32_t)gk * 2654435761u ^ ((uint32_t)kLen << 16);
	if (kLen > 0) {
		h ^= (uint32_t)kc[0] * 40503u;
		h ^= (uint32_t)kc[kLen - 1] * 65537u;
		if (kLen > 2) h ^= (uint32_t)kc[kLen >> 1] * 257u;
	}
	return (h ^ (h >> 12)) & 15u;
}

static inline void populate_late_way_c(
	WholeSiteMeta *site,
	int32_t gk,
	void *kObj,
	int kind,
	int slotType,
	int slotOrCode,
	int flags
) {
	int32_t kLen = hl_str_len(kObj);
	if (kLen < 0 || kLen > 15) return;
	if (site->lateWays == NULL) {
		site->lateWays = (WholePropWay*)calloc(16, sizeof(WholePropWay));
		if (site->lateWays == NULL) return;
	}
	WholePropWay *w = &site->lateWays[hash_late_way_c(gk, kObj)];
	w->guardKey = gk;
	w->kind = (int16_t)kind;
	w->slotType = (int16_t)slotType;
	w->expectedVt = 0;
	w->flags = (int16_t)flags;
	w->slotOrCode = slotOrCode;
	w->inlineKeyLen = (int16_t)kLen;
	if (kLen > 0)
		memcpy(w->inlineKeyChars, hl_str_ucs2(kObj), (size_t)kLen * 2);
}

static bool c_direct_string_prop_read(
	Avm2SljitCtx *ctx,
	WholeSiteMeta *site,
	void *rObj,
	hl_type *rt,
	int32_t gk,
	void *kObj,
	int32_t *outTag,
	double *outNum,
	void **outObj
) {
	/* 1. 16-way direct-mapped C micro-cache lookup */
	if (site->lateWays != NULL) {
		WholePropWay *lw = &site->lateWays[hash_late_way_c(gk, kObj)];
		if (lw->guardKey == gk && way_key_matches_str(lw, kObj)) {
			if (exec_prop_read_way(ctx, rObj, lw, outTag, outNum, outObj))
				return true;
		}
	}

	/* 2. Direct C lookup on SwfAvm2Record (`{}` object literals & records) */
	if (rt == g_swf_rec_hl_type) {
		uint8_t *rp = (uint8_t*)rObj;
		void *shapeObj = *(void**)(rp + g_rec_shape_off);
		if (shapeObj == NULL || rec_has_active_geom_type_c(rp, shapeObj))
			return false;
		int32_t slot = c_shape_find_slot(shapeObj, kObj);
		if (slot >= 0) {
			int kind = slot < 4 ? WAY_REC_INLINE : WAY_REC_EXT;
			WholePropWay tmpWay;
			tmpWay.kind = (int16_t)kind;
			tmpWay.slotOrCode = slot;
			tmpWay.flags = 0;
			if (exec_prop_read_way(ctx, rObj, &tmpWay, outTag, outNum, outObj)) {
				if (*outTag == AVM2_TAG_UNSET) *outTag = AVM2_TAG_UNDEFINED;
				populate_late_way_c(site, gk, kObj, kind, 0, slot, 0);
				return true;
			}
			return false;
		}
		if (!is_rec_builtin_method_name(kObj)) {
			*outTag = AVM2_TAG_UNDEFINED;
			*outNum = 0.0;
			*outObj = NULL;
			ctx->wholeFieldHits++;
			return true;
		}
		return false;
	}

	/* 3. Direct C lookup on SwfAvm2Object (fixed class traits + dynamic hidden-class shape slots) */
	if (rt == (hl_type*)g_swf_obj_hl_type) {
		if (rObj == ctx->slowIoObjs[35]) return false; /* vm.global */
		uint8_t *op = (uint8_t*)rObj;
		if (*(bool*)(op + g_obj_isstatic_off) || *(bool*)(op + g_obj_isevent_off))
			return false;
		void *cls = *(void**)(op + g_obj_classinfo_off);
		void *clip = *(void**)(op + g_obj_clip_off);
		if (cls != NULL) {
			int32_t tc = 0;
			int32_t sid = c_cls_find_fixed_slot(cls, kObj, &tc);
			if (sid > 0) {
				WholePropWay tmpWay;
				tmpWay.kind = WAY_FIXED_SLOT;
				tmpWay.slotType = (int16_t)tc;
				tmpWay.slotOrCode = sid;
				tmpWay.flags = clip != NULL ? 1 : 0;
				if (exec_prop_read_way(ctx, rObj, &tmpWay, outTag, outNum, outObj)) {
					populate_late_way_c(site, gk, kObj, WAY_FIXED_SLOT, tc, sid, tmpWay.flags);
					return true;
				}
				return false;
			}
			if (*(bool*)((uint8_t*)cls + g_cls_hasgetters_off))
				return false;
		}
		void *shapeObj = *(void**)(op + g_obj_shape_off);
		int32_t dSlot = c_shape_find_slot(shapeObj, kObj);
		if (dSlot >= 0) {
			WholePropWay tmpWay;
			tmpWay.kind = WAY_DYN_SHAPE;
			tmpWay.slotOrCode = dSlot;
			tmpWay.flags = 0;
			if (exec_prop_read_way(ctx, rObj, &tmpWay, outTag, outNum, outObj)) {
				populate_late_way_c(site, gk, kObj, WAY_DYN_SHAPE, 0, dSlot, 0);
				return true;
			}
		}
	}
	return false;
}

static bool c_direct_string_prop_write(
	Avm2SljitCtx *ctx,
	WholeSiteMeta *site,
	void *rObj,
	hl_type *rt,
	int32_t gk,
	void *kObj,
	int vTag,
	double vNum,
	void *vObj
) {
	/* 1. 16-way direct-mapped C micro-cache lookup */
	if (site->lateWays != NULL) {
		WholePropWay *lw = &site->lateWays[hash_late_way_c(gk, kObj)];
		if (lw->guardKey == gk && way_key_matches_str(lw, kObj)) {
			if (exec_prop_write_way(ctx, rObj, lw, vTag, vNum, vObj))
				return true;
		}
	}

	/* 2. Direct C write / cached shape transition on SwfAvm2Record */
	if (rt == g_swf_rec_hl_type) {
		uint8_t *rp = (uint8_t*)rObj;
		void *shapeObj = *(void**)(rp + g_rec_shape_off);
		if (shapeObj == NULL || rec_has_active_geom_type_c(rp, shapeObj) || c_str_eq_ascii(kObj, "__proto__", 9))
			return false;
		int32_t slot = c_shape_find_slot(shapeObj, kObj);
		if (slot >= 0) {
			int kind = slot < 4 ? WAY_REC_INLINE : WAY_REC_EXT;
			WholePropWay tmpWay;
			tmpWay.kind = (int16_t)kind;
			tmpWay.slotOrCode = slot;
			tmpWay.flags = 2;
			if (exec_prop_write_way(ctx, rObj, &tmpWay, vTag, vNum, vObj)) {
				populate_late_way_c(site, gk, kObj, kind, 0, slot, 2);
				return true;
			}
			return false;
		}
		/* 1-step cached shape transition for inline slots 0..3 (`{}` dynamic table buildup in tight loops) */
		void *tKey = *(void**)((uint8_t*)shapeObj + g_shape_tkey_off);
		void *tNext = *(void**)((uint8_t*)shapeObj + g_shape_tnext_off);
		if (tKey != NULL && tNext != NULL && hl_str_equals(tKey, kObj)) {
			int32_t nextSid = *(int32_t*)((uint8_t*)tNext + g_shape_id_off);
			int32_t nextCnt = *(int32_t*)((uint8_t*)tNext + g_shape_cnt_off);
			if (nextSid > 0 && nextCnt >= 1 && nextCnt <= 4) {
				int nSl = nextCnt - 1;
				*(void**)(rp + g_rec_shape_off) = tNext;
				*(int32_t*)(rp + g_rec_icid_off) = ++g_rec_next_ic_seq;
				if (*(int32_t*)(rp + g_rec_stag_off[nSl]) == AVM2_TAG_OBJ || vTag == AVM2_TAG_OBJ)
					*(int32_t*)(ctx->vmState + 40) = 1;
				*(int32_t*)(rp + g_rec_stag_off[nSl]) = vTag;
				*(double*)(rp + g_rec_snum_off[nSl])  = vNum;
				*(void**)(rp + g_rec_sobj_off[nSl])   = vTag == AVM2_TAG_OBJ ? vObj : NULL;
				bump_rec_dirty_c(ctx, rObj);
				ctx->wholeFieldHits++;
				return true;
			}
		}
		return false;
	}

	/* 3. Direct C write on SwfAvm2Object (fixed class traits + existing dynamic hidden-class shape slots) */
	if (rt == (hl_type*)g_swf_obj_hl_type) {
		if (*(int32_t*)(ctx->vmState + 28) != 0) return false; /* host watcher active */
		if (rObj == ctx->slowIoObjs[35]) return false;         /* vm.global */
		uint8_t *op = (uint8_t*)rObj;
		if (*(bool*)(op + g_obj_isstatic_off) || *(bool*)(op + g_obj_isevent_off))
			return false;
		void *cls = *(void**)(op + g_obj_classinfo_off);
		void *clip = *(void**)(op + g_obj_clip_off);
		if (cls != NULL) {
			int32_t tc = 0;
			int32_t sid = c_cls_find_fixed_slot(cls, kObj, &tc);
			if (sid > 0) {
				Avm2ObjJitHdr *hdr = get_obj_jithdr(rObj);
				if (write_fixed_slot_fast(ctx, rObj, hdr, sid, tc, 0, vTag, vNum, vObj)) {
					ctx->wholeFieldHits++;
					populate_late_way_c(site, gk, kObj, WAY_FIXED_SLOT, tc, sid, 2);
					return true;
				}
				return false;
			}
			if (*(bool*)((uint8_t*)cls + g_cls_hassetters_off))
				return false;
		}
		if (*(void**)(op + g_obj_uipeer_off) != NULL)
			return false;
		if (clip != NULL && is_clip_intercepted_write_name(kObj))
			return false;
		void *shapeObj = *(void**)(op + g_obj_shape_off);
		int32_t dSlot = c_shape_find_slot(shapeObj, kObj);
		if (dSlot >= 0) {
			WholePropWay tmpWay;
			tmpWay.kind = WAY_DYN_SHAPE;
			tmpWay.slotOrCode = dSlot;
			tmpWay.flags = 2;
			if (exec_prop_write_way(ctx, rObj, &tmpWay, vTag, vNum, vObj)) {
				populate_late_way_c(site, gk, kObj, WAY_DYN_SHAPE, 0, dSlot, 2);
				return true;
			}
		}
	}
	return false;
}

/* dstKind: 0=JDyn (rv), 2=JInt (ri), 3=JFloat (rf) */
static sljit_sw SLJIT_FUNC helper_prop_get(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw packedRecv,
	sljit_sw packedSiteAndKind
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstReg   = (int)(packedMethodAndDst & 0xFFFF);
	int isVRecv  = (int)((packedRecv >> 16) & 3);
	int recvReg  = (int)(packedRecv & 0xFFFF);
	int siteIdx  = (int)(packedSiteAndKind & 0xFFFF);
	int dstKind  = (int)((packedSiteAndKind >> 16) & 0xFF);

	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	int rTag;
	double rNum = 0.0;
	void *rObj = NULL;
	if (isVRecv == 2) {
		rObj = ctx->thisObj;
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	} else if (isVRecv == 1) {
		rTag = ctx->rvTag[recvReg];
		rNum = ctx->rvNum[recvReg];
		rObj = rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvReg] : NULL;
	} else {
		rObj = ctx->rp[recvReg];
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	}

	int32_t outTag = AVM2_TAG_UNDEFINED;
	double outNum = 0.0;
	void *outObj = NULL;
	bool hit = false;

	if (rTag == AVM2_TAG_OBJ && rObj != NULL) {
		hl_type *rt = *(hl_type**)rObj;
		int32_t gk = -1;
		if (rt == (hl_type*)g_swf_obj_hl_type) {
			gk = get_swf_obj_guard(rObj);
		} else if (rt == g_swf_rec_hl_type) {
			int32_t shId = -1;
			if (rec_can_use_shape_fast(rObj, &shId)) {
				gk = 0x60000000 | shId;
			} else {
				int32_t gmk = *(int32_t*)((uint8_t*)rObj + g_rec_geomkind_off);
				if (gmk != 0) gk = 0x68000000 | gmk;
			}
		} else if ((site->flags & 8) != 0) { /* isStringLen ("length") */
			if (rt == g_hl_string_type) {
				outTag = AVM2_TAG_INT;
				outNum = (double)hl_str_len(rObj);
				ctx->wholeFieldHits++;
				hit = true;
			} else if (rt == g_arr_dyn_type) {
				void *base = *(void**)((uint8_t*)rObj + g_arr_dyn_inner_off);
				if (base != NULL) {
					outTag = AVM2_TAG_INT;
					outNum = (double)(*(int32_t*)((uint8_t*)base + g_arr_i32_len_off));
					ctx->wholeFieldHits++;
					hit = true;
				}
			} else if (rt == g_swf_vec_hl_type) {
				uint8_t *vp = (uint8_t*)rObj;
				void *items = *(bool*)(vp + g_vec_isint_off) ? *(void**)(vp + g_vec_intitems_off)
					: (*(bool*)(vp + g_vec_isnum_off) ? *(void**)(vp + g_vec_fltitems_off) : *(void**)(vp + g_vec_objitems_off));
				if (items != NULL) {
					if (*(hl_type**)items == g_arr_dyn_type)
						items = *(void**)((uint8_t*)items + g_arr_dyn_inner_off);
					if (items != NULL) {
						outTag = AVM2_TAG_INT;
						outNum = (double)(*(int32_t*)((uint8_t*)items + g_arr_i32_len_off));
						ctx->wholeFieldHits++;
						hit = true;
					}
				}
			}
		}
		if (!hit && gk > 0) {
			if (site->propWays[0].guardKey == gk) {
				hit = exec_prop_read_way(ctx, rObj, &site->propWays[0], &outTag, &outNum, &outObj);
			} else if (site->propWays[1].guardKey == gk) {
				hit = exec_prop_read_way(ctx, rObj, &site->propWays[1], &outTag, &outNum, &outObj);
			} else if (site->propWays[0].guardKey != 0 && site->propWays[1].guardKey != 0 && is_hl_string(site->nameStrObj)) {
				hit = c_direct_string_prop_read(ctx, site, rObj, rt, gk, site->nameStrObj, &outTag, &outNum, &outObj);
			}
		}
	}

	if (!hit) {
		*(int32_t*)(ctx->vmState + 48) = rTag;
		*(double*)(ctx->vmState + 56)  = rNum;
		ctx->slowIoObjs[1]             = rObj;
		sljit_sw tr = call_whole_slow_host(ctx, WSLOW_PROP_GET, methodId, siteIdx, 0, site->pc, site->refund);
		if (tr != 0) return tr;
		outTag = *(int32_t*)(ctx->vmState + 48);
		outNum = *(double*)(ctx->vmState + 56);
		outObj = outTag == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	}

	if (dstKind == 0) {
		ctx->rvTag[dstReg] = outTag;
		ctx->rvNum[dstReg] = outNum;
		ctx->rvObj[dstReg] = outTag == AVM2_TAG_OBJ ? outObj : NULL;
	} else if (dstKind == 3) {
		if (outTag == AVM2_TAG_FLOAT || outTag == AVM2_TAG_INT || outTag == AVM2_TAG_BOOL) {
			ctx->rf[dstReg] = outNum;
		} else if (outTag == AVM2_TAG_NULL) {
			ctx->rf[dstReg] = 0.0;
		} else if (outTag == AVM2_TAG_UNDEFINED || outTag == AVM2_TAG_UNSET) {
			ctx->rf[dstReg] = NAN;
		} else {
			*(int32_t*)(ctx->vmState + 48) = outTag;
			*(double*)(ctx->vmState + 56)  = outNum;
			ctx->slowIoObjs[1]             = outObj;
			sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_NUMBER, site->pc, site->refund);
			if (tr != 0) return tr;
			ctx->rf[dstReg] = *(double*)(ctx->vmState + 56);
		}
	} else if (dstKind == 2) {
		if (outTag == AVM2_TAG_INT || outTag == AVM2_TAG_BOOL) {
			ctx->ri[dstReg] = (int32_t)outNum;
		} else if (outTag == AVM2_TAG_FLOAT) {
			ctx->ri[dstReg] = helper_as3_f2i(outNum);
		} else if (outTag == AVM2_TAG_NULL || outTag == AVM2_TAG_UNDEFINED || outTag == AVM2_TAG_UNSET) {
			ctx->ri[dstReg] = 0;
		} else {
			*(int32_t*)(ctx->vmState + 48) = outTag;
			*(double*)(ctx->vmState + 56)  = outNum;
			ctx->slowIoObjs[1]             = outObj;
			sljit_sw tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_INT32, site->pc, site->refund);
			if (tr != 0) return tr;
			ctx->ri[dstReg] = (int32_t)(*(double*)(ctx->vmState + 56));
		}
	}
	return 0;
}

/* valKind: 0=JDyn, 2=JInt, 3=JFloat, 4=JBool */
static sljit_sw SLJIT_FUNC helper_prop_set(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndVal,
	sljit_sw packedRecv,
	sljit_sw packedSiteAndKind
) {
	int methodId = (int)((packedMethodAndVal >> 16) & 0xFFFF);
	int valReg   = (int)(packedMethodAndVal & 0xFFFF);
	int isVRecv  = (int)((packedRecv >> 16) & 3);
	int recvReg  = (int)(packedRecv & 0xFFFF);
	int siteIdx  = (int)(packedSiteAndKind & 0xFFFF);
	int valKind  = (int)((packedSiteAndKind >> 16) & 0xFF);

	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	int rTag;
	double rNum = 0.0;
	void *rObj = NULL;
	if (isVRecv == 2) {
		rObj = ctx->thisObj;
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	} else if (isVRecv == 1) {
		rTag = ctx->rvTag[recvReg];
		rNum = ctx->rvNum[recvReg];
		rObj = rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvReg] : NULL;
	} else {
		rObj = ctx->rp[recvReg];
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	}

	int vTag;
	double vNum = 0.0;
	void *vObj = NULL;
	if (valKind == 0) {
		vTag = ctx->rvTag[valReg];
		vNum = ctx->rvNum[valReg];
		vObj = vTag == AVM2_TAG_OBJ ? ctx->rvObj[valReg] : NULL;
	} else if (valKind == 3) {
		vTag = AVM2_TAG_FLOAT;
		vNum = ctx->rf[valReg];
	} else if (valKind == 4) {
		vTag = AVM2_TAG_BOOL;
		vNum = ctx->ri[valReg] != 0 ? 1.0 : 0.0;
	} else {
		vTag = AVM2_TAG_INT;
		vNum = (double)ctx->ri[valReg];
	}

	if (rTag == AVM2_TAG_OBJ && rObj != NULL) {
		hl_type *rt = *(hl_type**)rObj;
		int32_t gk = -1;
		if (rt == (hl_type*)g_swf_obj_hl_type) {
			gk = get_swf_obj_guard(rObj);
		} else if (rt == g_swf_rec_hl_type) {
			int32_t shId = -1;
			if (rec_can_use_shape_fast(rObj, &shId)) {
				gk = 0x60000000 | shId;
			} else {
				int32_t gmk = *(int32_t*)((uint8_t*)rObj + g_rec_geomkind_off);
				if (gmk != 0) gk = 0x68000000 | gmk;
			}
		}
		if (gk > 0) {
			if (site->propWays[0].guardKey == gk && exec_prop_write_way(ctx, rObj, &site->propWays[0], vTag, vNum, vObj))
				return 0;
			if (site->propWays[1].guardKey == gk && exec_prop_write_way(ctx, rObj, &site->propWays[1], vTag, vNum, vObj))
				return 0;
			if (site->propWays[0].guardKey != 0 && site->propWays[1].guardKey != 0 && is_hl_string(site->nameStrObj)
			    && c_direct_string_prop_write(ctx, site, rObj, rt, gk, site->nameStrObj, vTag, vNum, vObj))
				return 0;
		}
	}
	if (rTag == AVM2_TAG_OBJ && rObj != NULL &&
	    write_queued_ui_peer_prop_fast(ctx, rObj, site->clipWriteCode, vTag, vNum))
		return 0;

	*(int32_t*)(ctx->vmState + 48) = rTag;
	*(double*)(ctx->vmState + 56)  = rNum;
	ctx->slowIoObjs[1]             = rObj;
	*(int32_t*)(ctx->vmState + 52) = vTag;
	*(double*)(ctx->vmState + 64)  = vNum;
	ctx->slowIoObjs[2]             = vObj;
	return call_whole_slow_host(ctx, WSLOW_PROP_SET, methodId, siteIdx, 0, site->pc, site->refund);
}

/* =========================================================================
 * Late Indexed Access (`obj[key]`: `Array`, `Vector`, `Object[String]`, `Record[String]`)
 * ========================================================================= */


/* =========================================================================
 * Native C Fast-Path for `flash.utils.Dictionary` (`SwfAvm2Dictionary`)
 * ========================================================================= */

enum {
	DICT_CKIND_OBJ = 1,
	DICT_CKIND_REC = 2,
	DICT_CKIND_INT = 3,
	DICT_CKIND_STR = 4
};

static inline uint32_t dict_fnv1a_hl_str(void *strPtr) {
	int32_t len = hl_str_len(strPtr);
	const uint16_t *chars = hl_str_ucs2(strPtr);
	uint32_t h = 0x811C9DC5u;
	for (int32_t i = 0; i < len; i++) {
		h ^= (uint32_t)chars[i];
		h *= 0x01000193u;
	}
	return h;
}

static inline uint32_t dict_mix_slot(int32_t kind, int32_t id) {
	uint32_t h = (uint32_t)id ^ ((uint32_t)kind * 0x9E3779B9u);
	h ^= (h >> 16);
	h *= 0x85EBCA6Bu;
	h ^= (h >> 13);
	return h;
}

static inline void** c_get_array_obj_data(void *arrPtr, int32_t *outLen) {
	if (arrPtr == NULL) return NULL;
	hl_type *t = *(hl_type**)arrPtr;
	if (t == g_arr_dyn_type) {
		arrPtr = *(void**)((uint8_t*)arrPtr + g_arr_dyn_inner_off);
		if (arrPtr == NULL) return NULL;
		t = *(hl_type**)arrPtr;
	}
	if (t != g_arr_obj_type) return NULL;
	*outLen = *(int32_t*)((uint8_t*)arrPtr + g_arr_obj_len_off);
	varray *va = *(varray**)((uint8_t*)arrPtr + g_arr_obj_arr_off);
	return va != NULL ? hl_aptr(va, void*) : NULL;
}

static inline bool c_classify_dict_key(int kTag, double kNum, void *kObj, int32_t *outKind, int32_t *outHash) {
	if (kTag == AVM2_TAG_OBJ && kObj != NULL) {
		hl_type *kt = *(hl_type**)kObj;
		if (kt == (hl_type*)g_swf_obj_hl_type) {
			int32_t oid = *(int32_t*)((uint8_t*)kObj + g_obj_objid_off);
			if (oid <= 0) return false;
			*outKind = DICT_CKIND_OBJ;
			*outHash = oid;
			return true;
		}
		if (kt == g_swf_rec_hl_type) {
			if (g_rec_meta_off < 0 || *(void**)((uint8_t*)kObj + g_rec_meta_off) != NULL)
				return false;
			int32_t rid = *(int32_t*)((uint8_t*)kObj + g_rec_icid_off);
			if (rid <= 0) return false;
			*outKind = DICT_CKIND_REC;
			*outHash = rid;
			return true;
		}
		if (kt == g_hl_string_type) {
			*outKind = DICT_CKIND_STR;
			*outHash = (int32_t)dict_fnv1a_hl_str(kObj);
			return true;
		}
		return false;
	}
	if (kTag == AVM2_TAG_INT) {
		*outKind = DICT_CKIND_INT;
		*outHash = (int32_t)kNum;
		return true;
	}
	if (kTag == AVM2_TAG_FLOAT && isfinite(kNum) && kNum >= -2147483648.0 && kNum <= 2147483647.0 && (double)(int32_t)kNum == kNum) {
		*outKind = DICT_CKIND_INT;
		*outHash = (int32_t)kNum;
		return true;
	}
	return false;
}

static inline int32_t c_probe_dict_index(uint8_t *dp, int32_t kind, int32_t hash, void *strKeyObj) {
	int32_t cap = *(int32_t*)(dp + g_dict_cap_off);
	if (cap <= 0) return -1;
	uint32_t mask = (uint32_t)(*(int32_t*)(dp + g_dict_mask_off));
	void *slotsArr  = *(void**)(dp + g_dict_slots_off);
	void *kindsArr  = *(void**)(dp + g_dict_kinds_off);
	void *hashesArr = *(void**)(dp + g_dict_hashes_off);
	if (!slotsArr || !kindsArr || !hashesArr) return -1;
	const int32_t *slots  = *(const int32_t**)((uint8_t*)slotsArr + g_arr_i32_bytes_off);
	const int32_t *kinds  = *(const int32_t**)((uint8_t*)kindsArr + g_arr_i32_bytes_off);
	const int32_t *hashes = *(const int32_t**)((uint8_t*)hashesArr + g_arr_i32_bytes_off);
	void **keysData = NULL;
	int32_t keysLen = 0;
	if (kind == DICT_CKIND_STR) {
		keysData = c_get_array_obj_data(*(void**)(dp + g_dict_keys_off), &keysLen);
		if (keysData == NULL) return -2;
	}
	uint32_t pos = dict_mix_slot(kind, hash) & mask;
	for (int32_t step = 0; step < cap; step++) {
		int32_t s = slots[pos];
		if (s == 0) return -1;
		if (kinds[pos] == kind && hashes[pos] == hash) {
			int32_t idx = s - 1;
			if (kind != DICT_CKIND_STR)
				return idx;
			if ((uint32_t)idx < (uint32_t)keysLen && is_hl_string(keysData[idx]) && hl_str_equals(keysData[idx], strKeyObj))
				return idx;
		}
		pos = (pos + 1u) & mask;
	}
	return -1;
}

static bool c_dict_fast_read(Avm2SljitCtx *ctx, void *dictObj, int kTag, double kNum, void *kObj, int32_t *outTag, double *outNum, void **outObj) {
	int32_t kind = 0, hash = 0;
	if (!c_classify_dict_key(kTag, kNum, kObj, &kind, &hash))
		return false;
	uint8_t *dp = (uint8_t*)dictObj;
	int32_t idx = c_probe_dict_index(dp, kind, hash, kObj);
	if (idx == -2)
		return false;
	if (idx < 0) {
		*outTag = AVM2_TAG_UNDEFINED;
		*outNum = 0.0;
		*outObj = NULL;
		ctx->wholeFieldHits++;
		return true;
	}
	void *vtArr = *(void**)(dp + g_dict_vtags_off);
	void *vnArr = *(void**)(dp + g_dict_vnums_off);
	int32_t vtLen = *(int32_t*)((uint8_t*)vtArr + g_arr_i32_len_off);
	if ((uint32_t)idx >= (uint32_t)vtLen)
		return false;
	int32_t vt = (*(const int32_t**)((uint8_t*)vtArr + g_arr_i32_bytes_off))[idx];
	double  vn = (*(const double**)((uint8_t*)vnArr + g_arr_f64_bytes_off))[idx];
	void   *vo = NULL;
	if (vt == AVM2_TAG_OBJ) {
		int32_t voLen = 0;
		void **voData = c_get_array_obj_data(*(void**)(dp + g_dict_vobjs_off), &voLen);
		if (voData == NULL || (uint32_t)idx >= (uint32_t)voLen)
			return false;
		vo = voData[idx];
	}
	*outTag = vt;
	*outNum = vn;
	*outObj = vo;
	ctx->wholeFieldHits++;
	return true;
}

static bool c_dict_fast_write(Avm2SljitCtx *ctx, void *dictObj, int kTag, double kNum, void *kObj, int vTag, double vNum, void *vObj) {
	int32_t kind = 0, hash = 0;
	if (!c_classify_dict_key(kTag, kNum, kObj, &kind, &hash))
		return false;
	uint8_t *dp = (uint8_t*)dictObj;
	int32_t idx = c_probe_dict_index(dp, kind, hash, kObj);
	if (idx < 0)
		return false; /* Brand-new key: delegate once to Haxe to append & index! */
	void *vtArr = *(void**)(dp + g_dict_vtags_off);
	void *vnArr = *(void**)(dp + g_dict_vnums_off);
	int32_t vtLen = *(int32_t*)((uint8_t*)vtArr + g_arr_i32_len_off);
	if ((uint32_t)idx >= (uint32_t)vtLen)
		return false;
	int32_t *vtPtr = *(int32_t**)((uint8_t*)vtArr + g_arr_i32_bytes_off);
	double  *vnPtr = *(double**)((uint8_t*)vnArr + g_arr_f64_bytes_off);
	int32_t prevTag = vtPtr[idx];
	if (vTag == AVM2_TAG_OBJ || prevTag == AVM2_TAG_OBJ) {
		int32_t voLen = 0;
		void **voData = c_get_array_obj_data(*(void**)(dp + g_dict_vobjs_off), &voLen);
		if (voData == NULL || (uint32_t)idx >= (uint32_t)voLen)
			return false;
		voData[idx] = (vTag == AVM2_TAG_OBJ) ? vObj : NULL;
		*(int32_t*)(ctx->vmState + 40) = 1;
	}
	vtPtr[idx] = vTag;
	vnPtr[idx] = vNum;
	int32_t *dc = (int32_t*)(ctx->vmState + 32);
	*(int32_t*)(dp + g_dict_dirtygen_off) = ++(*dc);
	return true;
}

static sljit_sw c_late_get_core(
	Avm2SljitCtx *ctx,
	int methodId,
	sljit_sw siteIdx,
	int rTag,
	double rNum,
	void *rObj,
	int kTag,
	double kNum,
	void *kObj,
	int32_t *outTag,
	double *outNum,
	void **outObj
) {
	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	if (rTag == AVM2_TAG_OBJ && rObj != NULL) {
		hl_type *rt = *(hl_type**)rObj;
		/* 0. Native C `flash.utils.Dictionary` fast-path (Object, Record, String, Int keys) */
		if (rt == g_swf_dict_hl_type) {
			if (c_dict_fast_read(ctx, rObj, kTag, kNum, kObj, outTag, outNum, outObj))
				return 0;
		}
		/* 1. Integer-indexed Array / Vector fast path */
		if (kTag == AVM2_TAG_INT || (kTag == AVM2_TAG_FLOAT && isfinite(kNum) && (double)(int32_t)kNum == kNum)) {
			int32_t idx = (int32_t)kNum;
			if (rt == g_arr_dyn_type && idx >= 0) {
				void *base = *(void**)((uint8_t*)rObj + g_arr_dyn_inner_off);
				if (base != NULL) {
					hl_type *bt = *(hl_type**)base;
					if (bt == g_arr_i32_type) {
						int32_t len = *(int32_t*)((uint8_t*)base + g_arr_i32_len_off);
						if (idx < len) {
							int32_t *ptr = *(int32_t**)((uint8_t*)base + g_arr_i32_bytes_off);
							*outTag = AVM2_TAG_INT;
							*outNum = (double)ptr[idx];
							*outObj = NULL;
							ctx->wholeFieldHits++;
							return 0;
						}
						*outTag = AVM2_TAG_UNDEFINED;
						*outNum = 0.0;
						*outObj = NULL;
						ctx->wholeFieldHits++;
						return 0;
					} else if (bt == g_arr_obj_type) {
						int32_t len = *(int32_t*)((uint8_t*)base + g_arr_obj_len_off);
						if (idx < len) {
							varray *va = *(varray**)((uint8_t*)base + g_arr_obj_arr_off);
							void *elem = hl_aptr(va, void*)[idx];
							unbox_hl_dynamic_to_val(elem, outTag, outNum, outObj);
						} else {
							*outTag = AVM2_TAG_UNDEFINED;
							*outNum = 0.0;
							*outObj = NULL;
						}
						ctx->wholeFieldHits++;
						return 0;
					}
				}
			} else if (rt == g_swf_vec_hl_type) {
				uint8_t *vp = (uint8_t*)rObj;
				if (*(bool*)(vp + g_vec_isint_off)) {
					void *ii = *(void**)(vp + g_vec_intitems_off);
					int32_t len = *(int32_t*)((uint8_t*)ii + g_arr_i32_len_off);
					if ((uint32_t)idx < (uint32_t)len) {
						int32_t *ptr = *(int32_t**)((uint8_t*)ii + g_arr_i32_bytes_off);
						*outTag = AVM2_TAG_INT;
						*outNum = (double)ptr[idx];
						*outObj = NULL;
						ctx->wholeFieldHits++;
						return 0;
					}
				} else if (*(bool*)(vp + g_vec_isnum_off)) {
					void *fi = *(void**)(vp + g_vec_fltitems_off);
					int32_t len = *(int32_t*)((uint8_t*)fi + g_arr_f64_len_off);
					if ((uint32_t)idx < (uint32_t)len) {
						double *ptr = *(double**)((uint8_t*)fi + g_arr_f64_bytes_off);
						*outTag = AVM2_TAG_FLOAT;
						*outNum = ptr[idx];
						*outObj = NULL;
						ctx->wholeFieldHits++;
						return 0;
					}
				} else {
					void *oi = *(void**)(vp + g_vec_objitems_off);
					void *base = oi != NULL ? *(void**)((uint8_t*)oi + g_arr_dyn_inner_off) : NULL;
					if (base != NULL && *(hl_type**)base == g_arr_obj_type) {
						int32_t len = *(int32_t*)((uint8_t*)base + g_arr_obj_len_off);
						if ((uint32_t)idx < (uint32_t)len) {
							varray *va = *(varray**)((uint8_t*)base + g_arr_obj_arr_off);
							void *elem = hl_aptr(va, void*)[idx];
							unbox_hl_dynamic_to_val(elem, outTag, outNum, outObj);
							ctx->wholeFieldHits++;
							return 0;
						}
					}
				}
			}
		}
		/* 2. 2-way String-keyed dynamic/fixed/record property IC (`card[k]` with `"k0"`/`"k1"`!) */
		else if (kTag == AVM2_TAG_OBJ && is_hl_string(kObj)) {
			int32_t gk = -1;
			if (rt == (hl_type*)g_swf_obj_hl_type) {
				gk = get_swf_obj_guard(rObj);
			} else if (rt == g_swf_rec_hl_type) {
				int32_t shId = -1;
				if (rec_can_use_shape_fast(rObj, &shId)) gk = 0x60000000 | shId;
			}
			if (gk > 0) {
				for (int w = 0; w < 2; w++) {
					WholePropWay *way = &site->propWays[w];
					if (way->guardKey == gk && way_key_matches_str(way, kObj)) {
						if (exec_prop_read_way(ctx, rObj, way, outTag, outNum, outObj))
							return 0;
					}
				}
				if (c_direct_string_prop_read(ctx, site, rObj, rt, gk, kObj, outTag, outNum, outObj))
					return 0;
			}
		}
	}

	*(int32_t*)(ctx->vmState + 48) = rTag;
	*(double*)(ctx->vmState + 56)  = rNum;
	ctx->slowIoObjs[1]             = rObj;
	*(int32_t*)(ctx->vmState + 52) = kTag;
	*(double*)(ctx->vmState + 64)  = kNum;
	ctx->slowIoObjs[2]             = kObj;
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_LATE_GET, methodId, (int)siteIdx, 0, site->pc, site->refund);
	if (tr != 0) return tr;
	int ot = *(int32_t*)(ctx->vmState + 48);
	*outTag = ot;
	*outNum = *(double*)(ctx->vmState + 56);
	*outObj = ot == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	return 0;
}

static sljit_sw SLJIT_FUNC helper_late_get(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw packedRecvAndKey,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	int recvV    = (int)((packedRecvAndKey >> 16) & 0xFFFF);
	int keyV     = (int)(packedRecvAndKey & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	int kTag = ctx->rvTag[keyV];
	return c_late_get_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		kTag, ctx->rvNum[keyV], kTag == AVM2_TAG_OBJ ? ctx->rvObj[keyV] : NULL,
		&ctx->rvTag[dstV], &ctx->rvNum[dstV], &ctx->rvObj[dstV]);
}

static sljit_sw SLJIT_FUNC helper_late_get_if(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw packedRecvAndIdx,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstF     = (int)(packedMethodAndDst & 0xFFFF);
	int recvV    = (int)((packedRecvAndIdx >> 16) & 0xFFFF);
	int idxI     = (int)(packedRecvAndIdx & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	int32_t ot = AVM2_TAG_UNDEFINED;
	double on = 0.0;
	void *oo = NULL;
	sljit_sw tr = c_late_get_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		AVM2_TAG_INT, (double)ctx->ri[idxI], NULL, &ot, &on, &oo);
	if (tr != 0) return tr;
	if (ot == AVM2_TAG_INT || ot == AVM2_TAG_FLOAT || ot == AVM2_TAG_BOOL) { ctx->rf[dstF] = on; return 0; }
	if (ot == AVM2_TAG_NULL) { ctx->rf[dstF] = 0.0; return 0; }
	if (ot == AVM2_TAG_UNDEFINED || ot == AVM2_TAG_UNSET) { ctx->rf[dstF] = NAN; return 0; }
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	*(int32_t*)(ctx->vmState + 48) = ot;
	*(double*)(ctx->vmState + 56)  = on;
	ctx->slowIoObjs[1]             = oo;
	tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_NUMBER, site->pc + 1, site->refund > 0 ? site->refund - 1 : 0);
	if (tr != 0) return tr;
	ctx->rf[dstF] = *(double*)(ctx->vmState + 56);
	return 0;
}

static sljit_sw SLJIT_FUNC helper_late_get_ii(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw packedRecvAndIdx,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstI     = (int)(packedMethodAndDst & 0xFFFF);
	int recvV    = (int)((packedRecvAndIdx >> 16) & 0xFFFF);
	int idxI     = (int)(packedRecvAndIdx & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	int32_t ot = AVM2_TAG_UNDEFINED;
	double on = 0.0;
	void *oo = NULL;
	sljit_sw tr = c_late_get_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		AVM2_TAG_INT, (double)ctx->ri[idxI], NULL, &ot, &on, &oo);
	if (tr != 0) return tr;
	if (ot == AVM2_TAG_INT || ot == AVM2_TAG_BOOL) { ctx->ri[dstI] = (int32_t)on; return 0; }
	if (ot == AVM2_TAG_FLOAT) { ctx->ri[dstI] = helper_as3_f2i(on); return 0; }
	if (ot == AVM2_TAG_NULL || ot == AVM2_TAG_UNDEFINED || ot == AVM2_TAG_UNSET) { ctx->ri[dstI] = 0; return 0; }
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	*(int32_t*)(ctx->vmState + 48) = ot;
	*(double*)(ctx->vmState + 56)  = on;
	ctx->slowIoObjs[1]             = oo;
	tr = call_whole_slow_host(ctx, WSLOW_COERCE, methodId, -1, WCOERCE_TO_INT32, site->pc + 1, site->refund > 0 ? site->refund - 1 : 0);
	if (tr != 0) return tr;
	ctx->ri[dstI] = (int32_t)(*(double*)(ctx->vmState + 56));
	return 0;
}

static sljit_sw c_late_set_core(
	Avm2SljitCtx *ctx,
	int methodId,
	sljit_sw siteIdx,
	int rTag,
	double rNum,
	void *rObj,
	int kTag,
	double kNum,
	void *kObj,
	int vTag,
	double vNum,
	void *vObj
) {
	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	if (rTag == AVM2_TAG_OBJ && rObj != NULL) {
		hl_type *rt = *(hl_type**)rObj;
		if (rt == g_swf_dict_hl_type) {
			if (c_dict_fast_write(ctx, rObj, kTag, kNum, kObj, vTag, vNum, vObj))
				return 0;
		}
		if (kTag == AVM2_TAG_INT || (kTag == AVM2_TAG_FLOAT && isfinite(kNum) && (double)(int32_t)kNum == kNum)) {
			int32_t idx = (int32_t)kNum;
			if (rt == g_arr_dyn_type && idx >= 0 && vTag == AVM2_TAG_INT) {
				void *base = *(void**)((uint8_t*)rObj + g_arr_dyn_inner_off);
				if (base != NULL && *(hl_type**)base == g_arr_i32_type) {
					int32_t len = *(int32_t*)((uint8_t*)base + g_arr_i32_len_off);
					if (idx < len) {
						int32_t *ptr = *(int32_t**)((uint8_t*)base + g_arr_i32_bytes_off);
						ptr[idx] = (int32_t)vNum;
						return 0;
					}
				}
			} else if (rt == g_swf_vec_hl_type) {
				uint8_t *vp = (uint8_t*)rObj;
				if (*(bool*)(vp + g_vec_isint_off) && (vTag == AVM2_TAG_INT || vTag == AVM2_TAG_FLOAT || vTag == AVM2_TAG_BOOL)) {
					void *ii = *(void**)(vp + g_vec_intitems_off);
					int32_t len = *(int32_t*)((uint8_t*)ii + g_arr_i32_len_off);
					if ((uint32_t)idx < (uint32_t)len) {
						int32_t *ptr = *(int32_t**)((uint8_t*)ii + g_arr_i32_bytes_off);
						ptr[idx] = (vTag == AVM2_TAG_FLOAT) ? helper_as3_f2i(vNum) : (int32_t)vNum;
						*(bool*)(vp + g_vec_dirty_off) = true;
						return 0;
					}
				} else if (*(bool*)(vp + g_vec_isnum_off) && (vTag == AVM2_TAG_FLOAT || vTag == AVM2_TAG_INT || vTag == AVM2_TAG_BOOL)) {
					void *fi = *(void**)(vp + g_vec_fltitems_off);
					int32_t len = *(int32_t*)((uint8_t*)fi + g_arr_f64_len_off);
					if ((uint32_t)idx < (uint32_t)len) {
						double *ptr = *(double**)((uint8_t*)fi + g_arr_f64_bytes_off);
						if (*(bool*)(vp + g_vec_isuint_off)) {
							uint32_t u = (vTag == AVM2_TAG_FLOAT) ? (uint32_t)helper_as3_f2i(vNum) : (uint32_t)(int32_t)vNum;
							ptr[idx] = (double)u;
						} else {
							ptr[idx] = vNum;
						}
						*(bool*)(vp + g_vec_dirty_off) = true;
						return 0;
					}
				} else if (g_vec_typecode_off >= 0) {
					int32_t etc = *(int32_t*)(vp + g_vec_typecode_off);
					bool okElem = false;
					void *storeElem = NULL;
					if (etc == AVM2_TYPE_ANY) {
						if (vTag == AVM2_TAG_OBJ) { storeElem = vObj; okElem = true; }
						else if (vTag == AVM2_TAG_NULL) { storeElem = NULL; okElem = true; }
						else if (vTag == AVM2_TAG_UNDEFINED) { storeElem = g_avm2_undef_obj; okElem = true; }
					} else if (etc == AVM2_TYPE_OBJECT) {
						if (vTag == AVM2_TAG_OBJ) { storeElem = vObj; okElem = true; }
						else if (vTag == AVM2_TAG_NULL || vTag == AVM2_TAG_UNDEFINED) { storeElem = NULL; okElem = true; }
					} else if (etc == AVM2_TYPE_STRING) {
						if (vTag == AVM2_TAG_NULL || vTag == AVM2_TAG_UNDEFINED) { storeElem = NULL; okElem = true; }
						else if (vTag == AVM2_TAG_OBJ && is_hl_string(vObj)) { storeElem = vObj; okElem = true; }
					}
					if (okElem) {
						int32_t voLen = 0;
						void **voData = c_get_array_obj_data(*(void**)(vp + g_vec_objitems_off), &voLen);
						if (voData != NULL && (uint32_t)idx < (uint32_t)voLen) {
							voData[idx] = storeElem;
							*(int32_t*)(ctx->vmState + 40) = 1;
							return 0;
						}
					}
				}
			}
		} else if (kTag == AVM2_TAG_OBJ && is_hl_string(kObj)) {
			int32_t gk = -1;
			if (rt == (hl_type*)g_swf_obj_hl_type) {
				gk = get_swf_obj_guard(rObj);
			} else if (rt == g_swf_rec_hl_type) {
				int32_t shId = -1;
				if (rec_can_use_shape_fast(rObj, &shId)) gk = 0x60000000 | shId;
			}
			if (gk > 0) {
				for (int w = 0; w < 2; w++) {
					WholePropWay *way = &site->propWays[w];
					if (way->guardKey == gk && way_key_matches_str(way, kObj)) {
						if (exec_prop_write_way(ctx, rObj, way, vTag, vNum, vObj))
							return 0;
					}
				}
				if (c_direct_string_prop_write(ctx, site, rObj, rt, gk, kObj, vTag, vNum, vObj))
					return 0;
			}
		}
	}

	*(int32_t*)(ctx->vmState + 48) = rTag;
	*(double*)(ctx->vmState + 56)  = rNum;
	ctx->slowIoObjs[1]             = rObj;
	*(int32_t*)(ctx->vmState + 52) = kTag;
	*(double*)(ctx->vmState + 64)  = kNum;
	ctx->slowIoObjs[2]             = kObj;
	*(int32_t*)(ctx->vmState + 80) = vTag;
	*(double*)(ctx->vmState + 88)  = vNum;
	ctx->slowIoObjs[3]             = vObj;
	return call_whole_slow_host(ctx, WSLOW_LATE_SET, methodId, (int)siteIdx, 0, site->pc, site->refund);
}

static sljit_sw SLJIT_FUNC helper_late_set(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndVal,
	sljit_sw packedRecvAndKey,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndVal >> 16) & 0xFFFF);
	int valV     = (int)(packedMethodAndVal & 0xFFFF);
	int recvV    = (int)((packedRecvAndKey >> 16) & 0xFFFF);
	int keyV     = (int)(packedRecvAndKey & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	int kTag = ctx->rvTag[keyV];
	int vTag = ctx->rvTag[valV];
	return c_late_set_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		kTag, ctx->rvNum[keyV], kTag == AVM2_TAG_OBJ ? ctx->rvObj[keyV] : NULL,
		vTag, ctx->rvNum[valV], vTag == AVM2_TAG_OBJ ? ctx->rvObj[valV] : NULL);
}

static sljit_sw SLJIT_FUNC helper_late_set_if(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndSrcF,
	sljit_sw packedRecvAndIdx,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndSrcF >> 16) & 0xFFFF);
	int srcF     = (int)(packedMethodAndSrcF & 0xFFFF);
	int recvV    = (int)((packedRecvAndIdx >> 16) & 0xFFFF);
	int idxI     = (int)(packedRecvAndIdx & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	return c_late_set_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		AVM2_TAG_INT, (double)ctx->ri[idxI], NULL, AVM2_TAG_FLOAT, ctx->rf[srcF], NULL);
}

static sljit_sw SLJIT_FUNC helper_late_set_ii(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndSrcI,
	sljit_sw packedRecvAndIdx,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndSrcI >> 16) & 0xFFFF);
	int srcI     = (int)(packedMethodAndSrcI & 0xFFFF);
	int recvV    = (int)((packedRecvAndIdx >> 16) & 0xFFFF);
	int idxI     = (int)(packedRecvAndIdx & 0xFFFF);
	int rTag = ctx->rvTag[recvV];
	return c_late_set_core(ctx, methodId, siteIdx, rTag, ctx->rvNum[recvV], rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvV] : NULL,
		AVM2_TAG_INT, (double)ctx->ri[idxI], NULL, AVM2_TAG_INT, (double)ctx->ri[srcI], NULL);
}

static sljit_sw SLJIT_FUNC helper_lex_get(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw siteIdx
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	/* Fast check if `this` matches a cached receiver slot/display property on GET_LEX */
	void *thisObj = ctx->thisObj;
	if (thisObj != NULL && *(hl_type**)thisObj == (hl_type*)g_swf_obj_hl_type) {
		int32_t gk = get_swf_obj_guard(thisObj);
		if (gk > 0) {
			if (site->propWays[0].guardKey == gk && exec_prop_read_way(ctx, thisObj, &site->propWays[0], &ctx->rvTag[dstV], &ctx->rvNum[dstV], &ctx->rvObj[dstV]))
				return 0;
			if (site->propWays[1].guardKey == gk && exec_prop_read_way(ctx, thisObj, &site->propWays[1], &ctx->rvTag[dstV], &ctx->rvNum[dstV], &ctx->rvObj[dstV]))
				return 0;
		}
	}

	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_LEX_GET, methodId, (int)siteIdx, (site->flags & 2) ? 1 : 0, site->pc, site->refund);
	if (tr != 0) return tr;
	int ot = *(int32_t*)(ctx->vmState + 48);
	ctx->rvTag[dstV] = ot;
	ctx->rvNum[dstV] = *(double*)(ctx->vmState + 56);
	ctx->rvObj[dstV] = ot == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	return 0;
}

/* =========================================================================
 * Pre-Shaped `{}` Object Literal (`ROP_NEW_REC`) & `[]` Array (`ROP_NEW_ARR`)
 * ========================================================================= */

static void extract_flat_arg_val(Avm2SljitCtx *ctx, int packedArg, int32_t *outTag, double *outNum, void **outObj) {
	int ak = (packedArg >> 16) & 0xFF;
	int ar = packedArg & 0xFFFF;
	switch (ak) {
		case 2: /* JInt */
			*outTag = AVM2_TAG_INT;
			*outNum = (double)ctx->ri[ar];
			*outObj = NULL;
			break;
		case 4: /* JBool */
			*outTag = AVM2_TAG_BOOL;
			*outNum = ctx->ri[ar] != 0 ? 1.0 : 0.0;
			*outObj = NULL;
			break;
		case 3: /* JFloat / uint */
			*outTag = AVM2_TAG_FLOAT;
			*outNum = ctx->rf[ar];
			*outObj = NULL;
			break;
		case 12: { /* JObj */
			void *p = ctx->rp[ar];
			if (p == NULL) {
				*outTag = AVM2_TAG_NULL;
				*outNum = 0.0;
				*outObj = NULL;
			} else {
				*outTag = AVM2_TAG_OBJ;
				*outNum = 0.0;
				*outObj = p;
			}
			break;
		}
		default: { /* JDyn (13 or 0) */
			int t = ctx->rvTag[ar];
			*outTag = t;
			*outNum = ctx->rvNum[ar];
			*outObj = t == AVM2_TAG_OBJ ? ctx->rvObj[ar] : NULL;
			break;
		}
	}
}

static sljit_sw SLJIT_FUNC helper_new_rec_fast(
	Avm2SljitCtx *ctx,
	sljit_sw packedCntAndDst,
	sljit_sw absShapeIdx,
	const int32_t *flat
) {
	int scopedP1 = (int)((packedCntAndDst >> 24) & 0xFF);
	int argCnt   = (int)((packedCntAndDst >> 16) & 0xFF);
	int dstV     = (int)(packedCntAndDst & 0xFFFF);
	void *shapeObj = hl_aptr(ctx->bundle->pinnedObjs, void*)[absShapeIdx];
	vdynamic *rec = NULL;
	uint8_t *rp = NULL;
	if (scopedP1 > 0 && scopedP1 <= 8 && ctx->slowIoObjs != NULL) {
		int poolIdx = 64 + ((ctx->cDepth & 7) << 3) + (scopedP1 - 1);
		vdynamic *cand = (vdynamic*)ctx->slowIoObjs[poolIdx];
		if (cand != NULL) {
			uint8_t *cp = (uint8_t*)cand;
			if (!(*(bool*)(cp + g_rec_isevent_off))
				&& *(int32_t*)(cp + g_rec_geomkind_off) == 0
				&& *(void**)(cp + g_rec_values_off) == NULL
				&& (g_rec_exttags_off < 0 || *(void**)(cp + g_rec_exttags_off) == NULL)
				&& *(void**)(cp + g_rec_ctrlhost_off) == NULL
				&& *(void**)(cp + g_rec_read_off) == NULL
				&& *(void**)(cp + g_rec_write_off) == NULL) {
				rec = cand;
				rp = cp;
				*(int32_t*)(rp + g_rec_stag_off[0]) = 0;
				*(int32_t*)(rp + g_rec_stag_off[1]) = 0;
				*(int32_t*)(rp + g_rec_stag_off[2]) = 0;
				*(int32_t*)(rp + g_rec_stag_off[3]) = 0;
				*(void**)(rp + g_rec_sobj_off[0]) = NULL;
				*(void**)(rp + g_rec_sobj_off[1]) = NULL;
				*(void**)(rp + g_rec_sobj_off[2]) = NULL;
				*(void**)(rp + g_rec_sobj_off[3]) = NULL;
				if (*(void**)(rp + g_rec_shape_off) != shapeObj) {
					*(void**)(rp + g_rec_shape_off) = shapeObj;
					*(int32_t*)(rp + g_rec_icid_off) = ++g_rec_next_ic_seq;
				}
			}
		}
		if (rec == NULL) {
			rec = hl_alloc_obj(g_swf_rec_hl_type);
			ctx->slowIoObjs[poolIdx] = rec;
			rp = (uint8_t*)rec;
			*(void**)(rp + g_rec_shape_off) = shapeObj;
			*(int32_t*)(rp + g_rec_icid_off) = ++g_rec_next_ic_seq;
		}
	} else {
		rec = hl_alloc_obj(g_swf_rec_hl_type);
		rp = (uint8_t*)rec;
		*(void**)(rp + g_rec_shape_off) = shapeObj;
		*(int32_t*)(rp + g_rec_icid_off) = ++g_rec_next_ic_seq;
	}
	int anyObj = 0;
	#define WRITE_REC_SLOT_DIRECT(SLOT_IDX) do { \
		int32_t enc = flat[SLOT_IDX]; \
		int kind = (enc >> 16) & 0xFF; \
		int reg  = enc & 0xFFFF; \
		if (kind == 2) { \
			*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_INT; \
			*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = (double)ctx->ri[reg]; \
		} else if (kind == 13 || kind == 0) { \
			int32_t vt = ctx->rvTag[reg]; \
			*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = vt; \
			*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->rvNum[reg]; \
			if (vt == AVM2_TAG_OBJ) { *(void**)(rp + g_rec_sobj_off[SLOT_IDX]) = ctx->rvObj[reg]; anyObj = 1; } \
		} else if (kind == 12) { \
			void *po = ctx->rp[reg]; \
			if (po != NULL) { *(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_OBJ; *(void**)(rp + g_rec_sobj_off[SLOT_IDX]) = po; anyObj = 1; } \
			else { *(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_NULL; } \
		} else if (kind == 3) { \
			*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_FLOAT; \
			*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->rf[reg]; \
		} else { \
			*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_BOOL; \
			*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->ri[reg] != 0 ? 1.0 : 0.0; \
		} \
	} while (0)
	if (argCnt >= 1) WRITE_REC_SLOT_DIRECT(0);
	if (argCnt >= 2) WRITE_REC_SLOT_DIRECT(1);
	if (argCnt >= 3) WRITE_REC_SLOT_DIRECT(2);
	if (argCnt == 4) WRITE_REC_SLOT_DIRECT(3);
	#undef WRITE_REC_SLOT_DIRECT
	if (anyObj) *(int32_t*)(ctx->vmState + 40) = 1;
	ctx->rvTag[dstV] = AVM2_TAG_OBJ;
	ctx->rvNum[dstV] = 0.0;
	ctx->rvObj[dstV] = rec;
	return 0;
}

static sljit_sw SLJIT_FUNC helper_new_rec(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw shapeConstIdx,
	sljit_sw callSiteIdx
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	Avm2SljitBundle *b = ctx->bundle;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	int argOff = m->callSiteOffsets[callSiteIdx];
	int argCnt = m->callSiteCounts[callSiteIdx];

	/* Fast unrolled C allocation for pre-shaped 0..4-property `{}` object literals */
	if (shapeConstIdx >= 0 && argCnt <= 4 && b->pinnedObjs != NULL && g_swf_rec_hl_type != NULL) {
		vdynamic *rec = hl_alloc_obj(g_swf_rec_hl_type);
		void *shapeObj = hl_aptr(b->pinnedObjs, void*)[m->objConstBase + (int)shapeConstIdx];
		uint8_t *rp = (uint8_t*)rec;
		*(void**)(rp + g_rec_shape_off) = shapeObj;
		*(int32_t*)(rp + g_rec_icid_off) = ++g_rec_next_ic_seq;
		const int32_t *flat = m->callArgsFlat + argOff;
		int anyObj = 0;
		#define WRITE_REC_SLOT_FAST(SLOT_IDX) do { \
			int32_t enc = flat[SLOT_IDX]; \
			int kind = (enc >> 16) & 0xFF; \
			int reg  = enc & 0xFFFF; \
			if (kind == 2) { \
				*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_INT; \
				*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = (double)ctx->ri[reg]; \
			} else if (kind == 13 || kind == 0) { \
				int32_t vt = ctx->rvTag[reg]; \
				*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = vt; \
				*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->rvNum[reg]; \
				if (vt == AVM2_TAG_OBJ) { *(void**)(rp + g_rec_sobj_off[SLOT_IDX]) = ctx->rvObj[reg]; anyObj = 1; } \
			} else if (kind == 12) { \
				void *po = ctx->rp[reg]; \
				if (po != NULL) { *(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_OBJ; *(void**)(rp + g_rec_sobj_off[SLOT_IDX]) = po; anyObj = 1; } \
				else { *(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_NULL; } \
			} else if (kind == 3) { \
				*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_FLOAT; \
				*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->rf[reg]; \
			} else { \
				*(int32_t*)(rp + g_rec_stag_off[SLOT_IDX]) = AVM2_TAG_BOOL; \
				*(double*)(rp + g_rec_snum_off[SLOT_IDX])  = ctx->ri[reg] != 0 ? 1.0 : 0.0; \
			} \
		} while (0)
		if (argCnt >= 1) WRITE_REC_SLOT_FAST(0);
		if (argCnt >= 2) WRITE_REC_SLOT_FAST(1);
		if (argCnt >= 3) WRITE_REC_SLOT_FAST(2);
		if (argCnt == 4) WRITE_REC_SLOT_FAST(3);
		#undef WRITE_REC_SLOT_FAST
		if (anyObj) *(int32_t*)(ctx->vmState + 40) = 1;
		ctx->rvTag[dstV] = AVM2_TAG_OBJ;
		ctx->rvNum[dstV] = 0.0;
		ctx->rvObj[dstV] = rec;
		return 0;
	}

	/* Slow fallback for >4-prop or computed-key object literals */
	*(int32_t*)(ctx->vmState + 72) = argCnt;
	int32_t *aTags = (int32_t*)(ctx->vmState + 128);
	double  *aNums = (double*)(ctx->vmState + 256);
	for (int i = 0; i < argCnt; i++) {
		extract_flat_arg_val(ctx, m->callArgsFlat[argOff + i], &aTags[i], &aNums[i], &ctx->slowIoObjs[3 + i]);
	}
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_NEW_ARR_OR_OBJ, methodId, (int)shapeConstIdx, 1, 0, 0);
	if (tr != 0) return tr;
	ctx->rvTag[dstV] = AVM2_TAG_OBJ;
	ctx->rvNum[dstV] = 0.0;
	ctx->rvObj[dstV] = ctx->slowIoObjs[0];
	return 0;
}

static sljit_sw SLJIT_FUNC helper_new_arr(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw callSiteIdx,
	sljit_sw packedPcRefund
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	int pc       = (int)(packedPcRefund & 0xFFFF);
	int refund   = (int)((packedPcRefund >> 16) & 0xFFFF);
	Avm2SljitMethodMeta *m = &ctx->bundle->methods[methodId];
	int argOff = m->callSiteOffsets[callSiteIdx];
	int argCnt = m->callSiteCounts[callSiteIdx];
	if (argCnt > 28) {
		*(int32_t*)(ctx->vmState + 0) += refund;
		*(int32_t*)(ctx->vmState + 8) = 2;
		return 2;
	}
	*(int32_t*)(ctx->vmState + 72) = argCnt;
	int32_t *aTags = (int32_t*)(ctx->vmState + 128);
	double  *aNums = (double*)(ctx->vmState + 256);
	for (int i = 0; i < argCnt; i++) {
		extract_flat_arg_val(ctx, m->callArgsFlat[argOff + i], &aTags[i], &aNums[i], &ctx->slowIoObjs[3 + i]);
	}
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_NEW_ARR_OR_OBJ, methodId, -1, 0, pc, refund);
	if (tr != 0) return tr;
	ctx->rvTag[dstV] = AVM2_TAG_OBJ;
	ctx->rvNum[dstV] = 0.0;
	ctx->rvObj[dstV] = ctx->slowIoObjs[0];
	return 0;
}

/* =========================================================================
 * Dynamic Arithmetic, Equality, Relational & String Helpers
 * ========================================================================= */

static sljit_s32 SLJIT_FUNC helper_str_eq(void *a, void *b) {
	if (a == b) return 1;
	if (a == NULL || b == NULL) return 0;
	if (!is_hl_string(a) || !is_hl_string(b)) return 0;
	return hl_str_equals(a, b) ? 1 : 0;
}

static sljit_sw SLJIT_FUNC helper_dyn_add(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw lhsV,
	sljit_sw packedRhsPcRefund
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstV     = (int)(packedMethodAndDst & 0xFFFF);
	int rhsV     = (int)(packedRhsPcRefund & 0x3FF);
	int siteIdx  = (int)((packedRhsPcRefund >> 10) & 0xFFFF);
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	int pc       = site->pc;
	int refund   = site->refund;

	int lt = ctx->rvTag[lhsV];
	int rt = ctx->rvTag[rhsV];
	double ln = ctx->rvNum[lhsV];
	double rn = ctx->rvNum[rhsV];

	/* 1. Pure numeric / boolean / null / undefined fast path */
	if (lt != AVM2_TAG_OBJ && rt != AVM2_TAG_OBJ) {
		double lv = (lt == AVM2_TAG_UNDEFINED || lt == AVM2_TAG_UNSET) ? NAN : ln;
		double rv = (rt == AVM2_TAG_UNDEFINED || rt == AVM2_TAG_UNSET) ? NAN : rn;
		ctx->rvTag[dstV] = AVM2_TAG_FLOAT;
		ctx->rvNum[dstV] = lv + rv;
		ctx->rvObj[dstV] = NULL;
		return 0;
	}

	void *lo = lt == AVM2_TAG_OBJ ? ctx->rvObj[lhsV] : NULL;
	void *ro = rt == AVM2_TAG_OBJ ? ctx->rvObj[rhsV] : NULL;

	/* 2. String + String or String + Int32 fast path in C */
	bool lStr = (lt == AVM2_TAG_OBJ && is_hl_string(lo));
	bool rStr = (rt == AVM2_TAG_OBJ && is_hl_string(ro));
	if (lStr && rStr) {
		int32_t la = hl_str_len(lo);
		int32_t lb = hl_str_len(ro);
		if (la == 0) {
			ctx->rvTag[dstV] = AVM2_TAG_OBJ; ctx->rvNum[dstV] = 0.0; ctx->rvObj[dstV] = ro;
			return 0;
		}
		if (lb == 0) {
			ctx->rvTag[dstV] = AVM2_TAG_OBJ; ctx->rvNum[dstV] = 0.0; ctx->rvObj[dstV] = lo;
			return 0;
		}
		vbyte *buf = hl_alloc_bytes((la + lb + 1) * 2);
		memcpy(buf, hl_str_ucs2(lo), (size_t)la * 2);
		memcpy(buf + (size_t)la * 2, hl_str_ucs2(ro), (size_t)lb * 2);
		((uint16_t*)buf)[la + lb] = 0;
		vdynamic *s = hl_alloc_obj(g_hl_string_type);
		*(vbyte**)((uint8_t*)s + g_str_bytes_off) = buf;
		*(int32_t*)((uint8_t*)s + g_str_len_off) = la + lb;
		ctx->rvTag[dstV] = AVM2_TAG_OBJ;
		ctx->rvNum[dstV] = 0.0;
		ctx->rvObj[dstV] = s;
		return 0;
	}
	if (lStr && rt == AVM2_TAG_INT) {
		void *rs = int32_to_hl_string((int32_t)rn);
		int32_t la = hl_str_len(lo);
		int32_t lb = hl_str_len(rs);
		if (la == 0) {
			ctx->rvTag[dstV] = AVM2_TAG_OBJ; ctx->rvNum[dstV] = 0.0; ctx->rvObj[dstV] = rs;
			return 0;
		}
		vbyte *buf = hl_alloc_bytes((la + lb + 1) * 2);
		memcpy(buf, hl_str_ucs2(lo), (size_t)la * 2);
		memcpy(buf + (size_t)la * 2, hl_str_ucs2(rs), (size_t)lb * 2);
		((uint16_t*)buf)[la + lb] = 0;
		vdynamic *s = hl_alloc_obj(g_hl_string_type);
		*(vbyte**)((uint8_t*)s + g_str_bytes_off) = buf;
		*(int32_t*)((uint8_t*)s + g_str_len_off) = la + lb;
		ctx->rvTag[dstV] = AVM2_TAG_OBJ;
		ctx->rvNum[dstV] = 0.0;
		ctx->rvObj[dstV] = s;
		return 0;
	}

	*(int32_t*)(ctx->vmState + 48) = lt;
	*(double*)(ctx->vmState + 56)  = ln;
	ctx->slowIoObjs[1]             = lo;
	*(int32_t*)(ctx->vmState + 52) = rt;
	*(double*)(ctx->vmState + 64)  = rn;
	ctx->slowIoObjs[2]             = ro;
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_DYN_OP, methodId, -1, WDYN_ADD, pc, refund);
	if (tr != 0) return tr;
	int ot = *(int32_t*)(ctx->vmState + 48);
	ctx->rvTag[dstV] = ot;
	ctx->rvNum[dstV] = *(double*)(ctx->vmState + 56);
	ctx->rvObj[dstV] = ot == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	return 0;
}

static sljit_sw SLJIT_FUNC helper_dyn_eq(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw lhsV,
	sljit_sw packedRhsFlags
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstI     = (int)(packedMethodAndDst & 0xFFFF);
	int rhsV     = (int)(packedRhsFlags & 0x3FF);
	int isStrict = (int)((packedRhsFlags >> 10) & 1);
	int isNeq    = (int)((packedRhsFlags >> 11) & 1);
	int siteIdx  = (int)((packedRhsFlags >> 12) & 0xFFFF);
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	int pc       = site->pc;
	int refund   = site->refund;

	int lt = ctx->rvTag[lhsV];
	int rt = ctx->rvTag[rhsV];
	double ln = ctx->rvNum[lhsV];
	double rn = ctx->rvNum[rhsV];
	void *lo = lt == AVM2_TAG_OBJ ? ctx->rvObj[lhsV] : NULL;
	void *ro = rt == AVM2_TAG_OBJ ? ctx->rvObj[rhsV] : NULL;
	if (lt == AVM2_TAG_OBJ && lo == NULL) lt = AVM2_TAG_NULL;
	if (rt == AVM2_TAG_OBJ && ro == NULL) rt = AVM2_TAG_NULL;

	int eq = -1;
	if ((lt == AVM2_TAG_INT || lt == AVM2_TAG_FLOAT) && (rt == AVM2_TAG_INT || rt == AVM2_TAG_FLOAT)) {
		eq = (ln == rn) ? 1 : 0;
	} else {
		bool lNull = (lt == AVM2_TAG_NULL || lt == AVM2_TAG_UNDEFINED || lt == AVM2_TAG_UNSET);
		bool rNull = (rt == AVM2_TAG_NULL || rt == AVM2_TAG_UNDEFINED || rt == AVM2_TAG_UNSET);
		if (lNull || rNull) {
			if (isStrict) {
				int nl = (lt == AVM2_TAG_UNSET) ? AVM2_TAG_UNDEFINED : lt;
				int nr = (rt == AVM2_TAG_UNSET) ? AVM2_TAG_UNDEFINED : rt;
				eq = (lNull && rNull && nl == nr) ? 1 : 0;
			} else {
				eq = (lNull && rNull) ? 1 : 0;
			}
		} else if (lt == AVM2_TAG_BOOL && rt == AVM2_TAG_BOOL) {
			eq = ((ln != 0.0) == (rn != 0.0)) ? 1 : 0;
		} else if (lt == AVM2_TAG_OBJ && rt == AVM2_TAG_OBJ) {
			if (lo == ro) {
				eq = 1;
			} else if (is_hl_string(lo) && is_hl_string(ro)) {
				eq = hl_str_equals(lo, ro) ? 1 : 0;
			} else if (isStrict || (*(hl_type**)lo != g_swf_xml_hl_type && *(hl_type**)lo != g_swf_xmllist_hl_type
				&& *(hl_type**)ro != g_swf_xml_hl_type && *(hl_type**)ro != g_swf_xmllist_hl_type)) {
				eq = 0;
			}
		} else if (isStrict) {
			eq = 0;
		}
	}

	if (eq < 0) {
		*(int32_t*)(ctx->vmState + 48) = lt;
		*(double*)(ctx->vmState + 56)  = ln;
		ctx->slowIoObjs[1]             = lo;
		*(int32_t*)(ctx->vmState + 52) = rt;
		*(double*)(ctx->vmState + 64)  = rn;
		ctx->slowIoObjs[2]             = ro;
		sljit_sw tr = call_whole_slow_host(ctx, WSLOW_DYN_OP, methodId, -1, WDYN_LOOSE_EQ, pc, refund);
		if (tr != 0) return tr;
		eq = (*(double*)(ctx->vmState + 56) != 0.0) ? 1 : 0;
	}

	ctx->ri[dstI] = isNeq ? (eq ^ 1) : eq;
	return 0;
}

static sljit_sw SLJIT_FUNC helper_dyn_cmp(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw lhsV,
	sljit_sw packedRhsCc
) {
	int methodId = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstI     = (int)(packedMethodAndDst & 0xFFFF);
	int rhsV     = (int)(packedRhsCc & 0x3FF);
	int cc       = (int)((packedRhsCc >> 10) & 0xF);
	int siteIdx  = (int)((packedRhsCc >> 14) & 0xFFFF);
	WholeSiteMeta *site = &ctx->bundle->methods[methodId].wholeSites[siteIdx];
	int pc       = site->pc;
	int refund   = site->refund;

	int lt = ctx->rvTag[lhsV];
	int rt = ctx->rvTag[rhsV];
	double ln = ctx->rvNum[lhsV];
	double rn = ctx->rvNum[rhsV];
	if ((lt == AVM2_TAG_INT || lt == AVM2_TAG_FLOAT || lt == AVM2_TAG_BOOL || lt == AVM2_TAG_NULL) &&
	    (rt == AVM2_TAG_INT || rt == AVM2_TAG_FLOAT || rt == AVM2_TAG_BOOL || rt == AVM2_TAG_NULL)) {
		double a = (lt == AVM2_TAG_NULL) ? 0.0 : ln;
		double b = (rt == AVM2_TAG_NULL) ? 0.0 : rn;
		int res = 0;
		switch (cc) {
			case CC_LT:     res = (a < b) ? 1 : 0; break;
			case CC_LTE:    res = (a <= b) ? 1 : 0; break;
			case CC_GT:     res = (a > b) ? 1 : 0; break;
			case CC_GTE:    res = (a >= b) ? 1 : 0; break;
			case CC_NOTLT:  res = !(a < b) ? 1 : 0; break;
			case CC_NOTLTE: res = !(a <= b) ? 1 : 0; break;
			case CC_NOTGT:  res = !(a > b) ? 1 : 0; break;
			default:        res = !(a >= b) ? 1 : 0; break;
		}
		ctx->ri[dstI] = res;
		return 0;
	}

	void *lo = lt == AVM2_TAG_OBJ ? ctx->rvObj[lhsV] : NULL;
	void *ro = rt == AVM2_TAG_OBJ ? ctx->rvObj[rhsV] : NULL;
	int wop = (cc == CC_LT || cc == CC_NOTLT) ? WDYN_CMP_LT
		: ((cc == CC_LTE || cc == CC_NOTLTE) ? WDYN_CMP_LTE
		: ((cc == CC_GT || cc == CC_NOTGT) ? WDYN_CMP_GT : WDYN_CMP_GTE));
	*(int32_t*)(ctx->vmState + 48) = lt;
	*(double*)(ctx->vmState + 56)  = ln;
	ctx->slowIoObjs[1]             = lo;
	*(int32_t*)(ctx->vmState + 52) = rt;
	*(double*)(ctx->vmState + 64)  = rn;
	ctx->slowIoObjs[2]             = ro;
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_DYN_OP, methodId, -1, wop, pc, refund);
	if (tr != 0) return tr;
	double out = *(double*)(ctx->vmState + 56);
	/* out is 1.0 (true), 0.0 (false), or -1.0 (undefined / NaN!) */
	int res;
	if (cc >= CC_NOTLT) {
		res = (out == 1.0) ? 0 : 1;
	} else {
		res = (out == 1.0) ? 1 : 0;
	}
	ctx->ri[dstI] = res;
	return 0;
}

/* =========================================================================
 * C-to-C Polymorphic Method Dispatch (`ROP_CALL_DYN`)
 * ========================================================================= */

static bool marshal_one_arg_to_callee(
	Avm2SljitBundle *calleeBundle,
	Avm2SljitMethodMeta *callee,
	int paramIdx,
	int argTag,
	double argNum,
	void *argObj,
	int32_t *nextRi, int *pI,
	double  *nextRf, int *pF,
	void   **nextRp, int *pP,
	int32_t *nextRvTag, double *nextRvNum, void **nextRvObj, int *pV
) {
	int pk = callee->paramKinds[paramIdx];
	int tc = callee->paramTypeCodes[paramIdx];
	if (pk == 2) { /* JInt */
		if (argTag == AVM2_TAG_INT || argTag == AVM2_TAG_BOOL) nextRi[(*pI)++] = (int32_t)argNum;
		else if (argTag == AVM2_TAG_FLOAT) nextRi[(*pI)++] = helper_as3_f2i(argNum);
		else if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET) nextRi[(*pI)++] = 0;
		else return false;
		return true;
	}
	if (pk == 4) { /* JBool */
		int bv;
		if (argTag == AVM2_TAG_BOOL || argTag == AVM2_TAG_INT) bv = (argNum != 0.0) ? 1 : 0;
		else if (argTag == AVM2_TAG_FLOAT) bv = (argNum != 0.0 && !isnan(argNum)) ? 1 : 0;
		else if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET) bv = 0;
		else if (argTag == AVM2_TAG_OBJ) {
			if (argObj == NULL || argObj == g_avm2_undef_obj) bv = 0;
			else if (is_hl_string(argObj)) bv = hl_str_len(argObj) != 0 ? 1 : 0;
			else bv = 1;
		} else return false;
		nextRi[(*pI)++] = bv;
		return true;
	}
	if (pk == 3) { /* JFloat (Number or uint) */
		if (tc == AVM2_TYPE_UINT) {
			uint32_t uv;
			if (argTag == AVM2_TAG_INT || argTag == AVM2_TAG_BOOL) uv = (uint32_t)(int32_t)argNum;
			else if (argTag == AVM2_TAG_FLOAT) uv = (uint32_t)helper_as3_f2i(argNum);
			else if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET) uv = 0;
			else return false;
			nextRf[(*pF)++] = (double)uv;
			return true;
		}
		if (argTag == AVM2_TAG_FLOAT || argTag == AVM2_TAG_INT || argTag == AVM2_TAG_BOOL) nextRf[(*pF)++] = argNum;
		else if (argTag == AVM2_TAG_NULL) nextRf[(*pF)++] = 0.0;
		else if (argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET) nextRf[(*pF)++] = NAN;
		else return false;
		return true;
	}
	if (pk == 12) { /* JObj (String or Custom Class) */
		if (tc == AVM2_TYPE_STRING) {
			if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET) {
				nextRp[(*pP)++] = NULL;
				return true;
			}
			if (argTag == AVM2_TAG_OBJ && is_hl_string(argObj)) {
				nextRp[(*pP)++] = argObj;
				return true;
			}
			if (argTag == AVM2_TAG_INT) {
				nextRp[(*pP)++] = int32_to_hl_string((int32_t)argNum);
				return true;
			}
			return false;
		}
		if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET || (argTag == AVM2_TAG_OBJ && argObj == NULL)) {
			nextRp[(*pP)++] = NULL;
			return true;
		}
		if (argTag == AVM2_TAG_OBJ) {
			int expVt = callee->paramExpectedVt[paramIdx];
			if (expVt > 0) {
				Avm2ObjJitHdr *ah = get_obj_jithdr(argObj);
				int actualVt = ah ? (callee->isWholeMethod ? ah->wholeVtableId : ah->vtableId) : -1;
				if (actualVt != expVt) return false;
			}
			nextRp[(*pP)++] = argObj;
			return true;
		}
		return false;
	}
	/* JDyn (13) */
	if (!callee->isWholeMethod) return false;
	if (tc == AVM2_TYPE_OBJECT && (argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET)) {
		int vi = (*pV)++;
		nextRvTag[vi] = AVM2_TAG_NULL;
		nextRvNum[vi] = 0.0;
		nextRvObj[vi] = NULL;
		return true;
	}
	if (tc == AVM2_TYPE_CUSTOM) {
		if (argTag == AVM2_TAG_NULL || argTag == AVM2_TAG_UNDEFINED || argTag == AVM2_TAG_UNSET || (argTag == AVM2_TAG_OBJ && argObj == NULL)) {
			int vi = (*pV)++;
			nextRvTag[vi] = AVM2_TAG_NULL;
			nextRvNum[vi] = 0.0;
			nextRvObj[vi] = NULL;
			return true;
		}
		if (argTag == AVM2_TAG_OBJ && argObj != NULL) {
			int expVt = callee->paramExpectedVt[paramIdx];
			hl_type *at = *(hl_type**)argObj;
			if ((expVt == -10 && at == g_arr_dyn_type) ||
			    (expVt == -11 && (at == (hl_type*)g_swf_fn_hl_type || at->kind == HFUN)) ||
			    (expVt == -12 && at == g_swf_xml_hl_type) ||
			    (expVt == -13 && at == g_swf_xmllist_hl_type)) {
				int vi = (*pV)++;
				nextRvTag[vi] = AVM2_TAG_OBJ;
				nextRvNum[vi] = 0.0;
				nextRvObj[vi] = argObj;
				return true;
			}
			if (expVt > 0 && at == (hl_type*)g_swf_obj_hl_type) {
				Avm2ObjJitHdr *ah = get_obj_jithdr(argObj);
				if (ah != NULL && ah->wholeVtableId == expVt) {
					int vi = (*pV)++;
					nextRvTag[vi] = AVM2_TAG_OBJ;
					nextRvNum[vi] = 0.0;
					nextRvObj[vi] = argObj;
					return true;
				}
			}
			if (*(hl_type**)argObj == (hl_type*)g_swf_obj_hl_type) {
				int32_t agk = get_swf_obj_guard(argObj);
				if (agk > 0 && (agk == callee->paramOkGuard0[paramIdx] || agk == callee->paramOkGuard1[paramIdx])) {
					int vi = (*pV)++;
					nextRvTag[vi] = AVM2_TAG_OBJ;
					nextRvNum[vi] = 0.0;
					nextRvObj[vi] = argObj;
					return true;
				}
			}
		}
		return false;
	}
	int vi = (*pV)++;
	nextRvTag[vi] = argTag;
	nextRvNum[vi] = argNum;
	nextRvObj[vi] = argTag == AVM2_TAG_OBJ ? argObj : NULL;
	return true;
}

static void store_call_return_to_dst(
	Avm2SljitCtx *ctx,
	int dstReg,
	int dstKind,
	int outTag,
	double outNum,
	void *outObj
) {
	if (dstReg < 0 || dstKind == 1) return;
	if (dstKind == 13 || dstKind == 0) { /* JDyn */
		ctx->rvTag[dstReg] = outTag;
		ctx->rvNum[dstReg] = outNum;
		ctx->rvObj[dstReg] = outTag == AVM2_TAG_OBJ ? outObj : NULL;
	} else if (dstKind == 3) { /* JFloat */
		if (outTag == AVM2_TAG_FLOAT || outTag == AVM2_TAG_INT || outTag == AVM2_TAG_BOOL) ctx->rf[dstReg] = outNum;
		else if (outTag == AVM2_TAG_NULL) ctx->rf[dstReg] = 0.0;
		else ctx->rf[dstReg] = NAN;
	} else if (dstKind == 2 || dstKind == 4) { /* JInt / JBool */
		if (dstKind == 4) {
			if (outTag == AVM2_TAG_BOOL || outTag == AVM2_TAG_INT) ctx->ri[dstReg] = outNum != 0.0 ? 1 : 0;
			else if (outTag == AVM2_TAG_FLOAT) ctx->ri[dstReg] = (outNum != 0.0 && !isnan(outNum)) ? 1 : 0;
			else if (outTag == AVM2_TAG_OBJ && outObj != NULL && outObj != g_avm2_undef_obj)
				ctx->ri[dstReg] = is_hl_string(outObj) ? (hl_str_len(outObj) != 0 ? 1 : 0) : 1;
			else ctx->ri[dstReg] = 0;
		} else {
			if (outTag == AVM2_TAG_INT || outTag == AVM2_TAG_BOOL) ctx->ri[dstReg] = (int32_t)outNum;
			else if (outTag == AVM2_TAG_FLOAT) ctx->ri[dstReg] = helper_as3_f2i(outNum);
			else ctx->ri[dstReg] = 0;
		}
	} else if (dstKind == 12) { /* JObj */
		ctx->rp[dstReg] = (outTag == AVM2_TAG_OBJ) ? outObj : NULL;
	}
}

static sljit_sw SLJIT_FUNC helper_call_dyn(
	Avm2SljitCtx *ctx,
	sljit_sw packedMethodAndDst,
	sljit_sw packedRecvAndKinds,
	sljit_sw packedCallAndMetaSite
) {
	int callerId   = (int)((packedMethodAndDst >> 16) & 0xFFFF);
	int dstReg     = (int)(int16_t)(packedMethodAndDst & 0xFFFF);
	int recvReg    = (int)(packedRecvAndKinds & 0xFFFF);
	int isVRecv    = (int)((packedRecvAndKinds >> 16) & 3);
	int dstKind    = (int)((packedRecvAndKinds >> 18) & 0x1F);
	int callArgIdx = (int)(packedCallAndMetaSite & 0xFFFF);
	int metaSiteIdx= (int)((packedCallAndMetaSite >> 16) & 0xFFFF);

	Avm2SljitBundle *callerBundle = ctx->bundle;
	Avm2SljitMethodMeta *caller = &callerBundle->methods[callerId];
	WholeSiteMeta *site = &caller->wholeSites[metaSiteIdx];
	int argOff = caller->callSiteOffsets[callArgIdx];
	int argCnt = caller->callSiteCounts[callArgIdx];

	int rTag;
	double rNum = 0.0;
	void *rObj = NULL;
	if (site->siteKind == 5 || (site->flags & 4) != 0 || isVRecv == 2) {
		/* Lexical or `this.foo(...)` call */
		rObj = ctx->thisObj;
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	} else if (isVRecv == 1) {
		rTag = ctx->rvTag[recvReg];
		rNum = ctx->rvNum[recvReg];
		rObj = rTag == AVM2_TAG_OBJ ? ctx->rvObj[recvReg] : NULL;
	} else {
		rObj = ctx->rp[recvReg];
		rTag = rObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL;
	}

	/* 0. Fast-paths & dedicated handling for extended WholeJit opcode sites (siteKind >= 14) */
	if (site->siteKind >= 14) {
		if (site->siteKind == 16) { /* SITE_GET_GLOBAL_SCOPE */
			void *gObj = ctx->slowIoObjs[35];
			store_call_return_to_dst(ctx, dstReg, dstKind, gObj != NULL ? AVM2_TAG_OBJ : AVM2_TAG_NULL, 0.0, gObj);
			return 0;
		}
		if (site->siteKind == 14) { /* SITE_GET_SLOT */
			int slotId = site->namePoolIdx;
			if (rTag == AVM2_TAG_OBJ && rObj != NULL && rObj != ctx->slowIoObjs[35] && *(hl_type**)rObj == (hl_type*)g_swf_obj_hl_type) {
				Avm2ObjJitHdr *hdr = get_obj_jithdr(rObj);
				void *clip = *(void**)((uint8_t*)rObj + g_obj_clip_off);
				if (hdr != NULL && slotId > 0 && (unsigned)slotId < (unsigned)hdr->slotLen) {
					int t = hdr->slotTags[slotId];
					if (t != AVM2_TAG_UNSET && !(clip != NULL && t == AVM2_TAG_NULL)) {
						ctx->wholeFieldHits++;
						store_call_return_to_dst(ctx, dstReg, dstKind, t, hdr->slotNums[slotId], t == AVM2_TAG_OBJ ? hdr->slotObjs[slotId] : NULL);
						return 0;
					}
				}
			}
		} else if (site->siteKind == 17) { /* SITE_HAS_NEXT2 (packed objV, idxV in namePoolIdx) */
			int objV = site->namePoolIdx & 0xFFFF;
			int idxV = (site->namePoolIdx >> 16) & 0xFFFF;
			int oT = ctx->rvTag[objV];
			double oN = ctx->rvNum[objV];
			void *oO = oT == AVM2_TAG_OBJ ? ctx->rvObj[objV] : NULL;
			int iT = ctx->rvTag[idxV];
			double iN = ctx->rvNum[idxV];
			if (oT == AVM2_TAG_NULL || oT == AVM2_TAG_UNDEFINED || oT == AVM2_TAG_UNSET || (oT == AVM2_TAG_OBJ && oO == NULL)) {
				ctx->rvTag[idxV] = AVM2_TAG_INT; ctx->rvNum[idxV] = 0.0; ctx->rvObj[idxV] = NULL;
				ctx->rvTag[objV] = AVM2_TAG_NULL; ctx->rvNum[objV] = 0.0; ctx->rvObj[objV] = NULL;
				store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_BOOL, 0.0, NULL);
				return 0;
			}
			if (oT == AVM2_TAG_OBJ && *(hl_type**)oO == g_arr_dyn_type && (iT == AVM2_TAG_INT || iT == AVM2_TAG_FLOAT)) {
				void *base = *(void**)((uint8_t*)oO + g_arr_dyn_inner_off);
				if (base != NULL) {
					int32_t len = *(int32_t*)((uint8_t*)base + g_arr_i32_len_off);
					int32_t nextIdx = (int32_t)iN + 1;
					bool more = nextIdx <= len;
					ctx->rvTag[idxV] = AVM2_TAG_INT;
					ctx->rvNum[idxV] = more ? (double)nextIdx : 0.0;
					ctx->rvObj[idxV] = NULL;
					if (!more) {
						ctx->rvTag[objV] = AVM2_TAG_NULL;
						ctx->rvNum[objV] = 0.0;
						ctx->rvObj[objV] = NULL;
					}
					store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_BOOL, more ? 1.0 : 0.0, NULL);
					return 0;
				}
			}
			*(int32_t*)(ctx->vmState + 48) = oT;
			*(double*)(ctx->vmState + 56)  = oN;
			ctx->slowIoObjs[1]             = oO;
			*(int32_t*)(ctx->vmState + 52) = iT;
			*(double*)(ctx->vmState + 64)  = iN;
			ctx->slowIoObjs[2]             = iT == AVM2_TAG_OBJ ? ctx->rvObj[idxV] : NULL;
			*(int32_t*)(ctx->vmState + 72) = 0;
			sljit_sw trH = call_whole_slow_host(ctx, WSLOW_CALL_PROP, callerId, metaSiteIdx, site->siteKind, site->pc, site->refund);
			if (trH != 0) return trH;
			int newOT = *(int32_t*)(ctx->vmState + 80);
			ctx->rvTag[objV] = newOT;
			ctx->rvNum[objV] = *(double*)(ctx->vmState + 88);
			ctx->rvObj[objV] = newOT == AVM2_TAG_OBJ ? ctx->slowIoObjs[3] : NULL;
			ctx->slowIoObjs[3] = NULL;
			ctx->rvTag[idxV] = AVM2_TAG_INT;
			ctx->rvNum[idxV] = *(double*)(ctx->vmState + 64);
			ctx->rvObj[idxV] = NULL;
			int outTH = *(int32_t*)(ctx->vmState + 48);
			double outNH = *(double*)(ctx->vmState + 56);
			store_call_return_to_dst(ctx, dstReg, dstKind, outTH, outNH, NULL);
			return 0;
		} else if ((site->siteKind == 18 || site->siteKind == 19) && rTag == AVM2_TAG_OBJ && rObj != NULL && *(hl_type**)rObj == g_arr_dyn_type && argCnt == 1) {
			/* SITE_NEXT_VALUE (18) / SITE_NEXT_NAME (19) fast-path on dense/boxed Array */
			int32_t aT0; double aN0; void *aO0;
			extract_flat_arg_val(ctx, caller->callArgsFlat[argOff], &aT0, &aN0, &aO0);
			if (aT0 == AVM2_TAG_INT) {
				int32_t idx = (int32_t)aN0 - 1;
				if (site->siteKind == 19) {
					store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_INT, (double)idx, NULL);
					return 0;
				}
				void *base = *(void**)((uint8_t*)rObj + g_arr_dyn_inner_off);
				if (base != NULL) {
					int32_t len = *(int32_t*)((uint8_t*)base + g_arr_i32_len_off);
					if ((unsigned)idx < (unsigned)len) {
						hl_type *bt = *(hl_type**)base;
						if (bt == g_arr_i32_type) {
							int32_t iv = (*(int32_t**)((uint8_t*)base + g_arr_i32_bytes_off))[idx];
							store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_INT, (double)iv, NULL);
							return 0;
						} else if (bt == g_arr_f64_type) {
							double fv = (*(double**)((uint8_t*)base + g_arr_f64_bytes_off))[idx];
							store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_FLOAT, fv, NULL);
							return 0;
						} else if (bt == g_arr_obj_type) {
							varray *va = *(varray**)((uint8_t*)base + g_arr_obj_arr_off);
							void *elem = hl_aptr(va, void*)[idx];
							int32_t eT; double eN; void *eO;
							unbox_hl_dynamic_to_val(elem, &eT, &eN, &eO);
							store_call_return_to_dst(ctx, dstReg, dstKind, eT, eN, eO);
							return 0;
						}
					} else {
						store_call_return_to_dst(ctx, dstReg, dstKind, AVM2_TAG_UNDEFINED, 0.0, NULL);
						return 0;
					}
				}
			}
		}
		goto whole_slow_call_dispatch;
	}

	/* 1. Try 4-way C-to-C native dispatch IC! */
	if (rTag == AVM2_TAG_OBJ && rObj != NULL && *(hl_type**)rObj == (hl_type*)g_swf_obj_hl_type) {
		int32_t gk = *(int32_t*)((uint8_t*)rObj + g_obj_icguard_off);
		if (gk <= 0) gk = *(int32_t*)((uint8_t*)rObj + g_obj_clipguard_off);
		if (gk > 0) {
			WholeCallWay *hitWay = NULL;
			if (site->callWays[0].guardKey == gk && site->callWays[0].expectedGlobalGen == 0) {
				hitWay = &site->callWays[0];
			} else if (site->callWays[1].guardKey == gk && site->callWays[1].expectedGlobalGen == 0) {
				hitWay = &site->callWays[1];
			} else {
				int32_t curVmId = *(int32_t*)(ctx->vmState + 96);
				int32_t curGGen = *(int32_t*)(ctx->vmState + 100);
				for (int w = 0; w < 4; w++) {
					if (site->callWays[w].guardKey == gk) {
						WholeCallWay *cand = &site->callWays[w];
						if (cand->expectedGlobalGen == 0 || (cand->expectedVmId == curVmId && cand->expectedGlobalGen == curGGen)) {
							hitWay = cand;
							break;
						}
					}
				}
			}
			if (hitWay != NULL && hitWay->bundle != NULL && hitWay->bundle->isAlive) {
				Avm2SljitBundle *tBundle = hitWay->bundle;
				Avm2SljitMethodMeta *callee = &tBundle->methods[hitWay->targetMethodId];
				Avm2ObjJitHdr *tHdr = *(Avm2ObjJitHdr**)((uint8_t*)rObj + g_obj_jithdr_off);
				int32_t curHh = *(int32_t*)(ctx->vmState + 28);
				/* Ultra-lean direct C-to-SLJIT fast-path for scalar Typed SLJIT callees (`!hitWay->isWhole && callee->numPtrRegs == 0`) */
				if (!hitWay->isWhole && callee->numPtrRegs == 0 && tHdr != NULL && tHdr->vtableId > 0 && argCnt == callee->paramCount
				    && (!callee->writesAnySlot || curHh == 0 || (curHh == 3 && ctx->slowIoObjs[63] != NULL))) {
					int32_t *depthPtr = (int32_t*)(ctx->vmState + 4);
					int32_t *trapPtr  = (int32_t*)(ctx->vmState + 8);
					int32_t nextDepth = (*depthPtr) + 1;
					if (nextDepth > 64 || ctx->cDepth >= 66) {
						*(int32_t*)(ctx->vmState + 0) += site->refund;
						*trapPtr = 2;
						*(int32_t*)(ctx->vmState + 12) = site->pc;
						return 2;
					}
					int32_t *nextRi = ctx->ri + caller->numIntRegs;
					double  *nextRf = ctx->rf + caller->numFloatRegs;
					if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP ||
					    (nextRf - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP) {
						*(int32_t*)(ctx->vmState + 0) += site->refund;
						*trapPtr = 2;
						*(int32_t*)(ctx->vmState + 12) = site->pc;
						return 2;
					}
					int pI = 0, pF = 0;
					bool fastOk = true;
					const int32_t *cArgs = caller->callArgsFlat + argOff;
					for (int i = 0; i < argCnt; i++) {
						int pk = callee->paramKinds[i];
						int32_t enc = cArgs[i];
						int ak = (enc >> 16) & 0xFF;
						int ar = enc & 0xFFFF;
						if (pk == 2) {
							if (ak == 2 || ak == 4) { nextRi[pI++] = ctx->ri[ar]; continue; }
							if (ak == 3) { nextRi[pI++] = helper_as3_f2i(ctx->rf[ar]); continue; }
							if (ak == 13 || ak == 0) {
								int vt = ctx->rvTag[ar];
								if (vt == AVM2_TAG_INT || vt == AVM2_TAG_BOOL) { nextRi[pI++] = (int32_t)ctx->rvNum[ar]; continue; }
								if (vt == AVM2_TAG_FLOAT) { nextRi[pI++] = helper_as3_f2i(ctx->rvNum[ar]); continue; }
								if (vt == AVM2_TAG_NULL || vt == AVM2_TAG_UNDEFINED || vt == AVM2_TAG_UNSET) { nextRi[pI++] = 0; continue; }
							}
						} else if (pk == 3) {
							if (ak == 3) { nextRf[pF++] = ctx->rf[ar]; continue; }
							if (ak == 2 || ak == 4) { nextRf[pF++] = (double)ctx->ri[ar]; continue; }
							if (ak == 13 || ak == 0) {
								int vt = ctx->rvTag[ar];
								if (vt == AVM2_TAG_FLOAT || vt == AVM2_TAG_INT || vt == AVM2_TAG_BOOL) { nextRf[pF++] = ctx->rvNum[ar]; continue; }
								if (vt == AVM2_TAG_NULL) { nextRf[pF++] = 0.0; continue; }
								if (vt == AVM2_TAG_UNDEFINED || vt == AVM2_TAG_UNSET) { nextRf[pF++] = NAN; continue; }
							}
						} else if (pk == 4) {
							if (ak == 4) { nextRi[pI++] = ctx->ri[ar]; continue; }
							if (ak == 2) { nextRi[pI++] = ctx->ri[ar] != 0 ? 1 : 0; continue; }
							if (ak == 3) { double d = ctx->rf[ar]; nextRi[pI++] = (d != 0.0 && !isnan(d)) ? 1 : 0; continue; }
						}
						fastOk = false;
						break;
					}
					if (fastOk) {
						for (int z = pI; z < callee->numLocalIntRegs; z++) nextRi[z] = 0;
						for (int z = pF; z < callee->numLocalFloatRegs; z++) nextRf[z] = 0.0;
						int32_t *savedRi   = ctx->ri;
						double  *savedRf   = ctx->rf;
						void    *savedThis = ctx->thisObj;
						int32_t *savedTags = ctx->slotTags;
						double  *savedNums = ctx->slotNums;
						ctx->ri       = nextRi;
						ctx->rf       = nextRf;
						ctx->thisObj  = rObj;
						ctx->slotTags = tHdr->slotTags;
						ctx->slotNums = tHdr->slotNums;
						ctx->bundle   = tBundle;
						*depthPtr     = nextDepth;

						ctx->wholeCallHits++;
						sljit_sw subTrap = callee->fn(ctx);

						*depthPtr     = nextDepth - 1;
						ctx->ri       = savedRi;
						ctx->rf       = savedRf;
						ctx->thisObj  = savedThis;
						ctx->slotTags = savedTags;
						ctx->slotNums = savedNums;
						ctx->bundle   = callerBundle;

						if (callee->writesAnySlot || tHdr->dirtyFlag) {
							tHdr->dirtyFlag = 0;
							bump_obj_dirty_c(ctx, rObj);
						}
						if (subTrap != 0 || *trapPtr != 0) {
							if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
							*(int32_t*)(ctx->vmState + 0) += site->refund;
							return *trapPtr;
						}
						if (dstReg >= 0 && dstKind != 1) {
							if (dstKind == 13 || dstKind == 0) {
								if (callee->retKind == 1) {
									ctx->rvTag[dstReg] = AVM2_TAG_NULL;
									ctx->rvNum[dstReg] = 0.0;
								} else {
									ctx->rvTag[dstReg] = callee->retTag;
									ctx->rvNum[dstReg] = *(double*)(ctx->vmState + 16);
								}
								ctx->rvObj[dstReg] = NULL;
							} else {
								double outN = callee->retKind == 1 ? 0.0 : *(double*)(ctx->vmState + 16);
								int outT = callee->retKind == 1 ? AVM2_TAG_NULL : callee->retTag;
								store_call_return_to_dst(ctx, dstReg, dstKind, outT, outN, NULL);
							}
						}
						return 0;
					}
				}
				bool sigOk = tHdr != NULL && (hitWay->isWhole
					? (tHdr->wholeVtableId > 0 && argCnt >= callee->minArgs && argCnt <= callee->paramCount)
					: (tHdr->vtableId > 0 && argCnt == callee->paramCount && (!callee->writesAnySlot || curHh == 0 || (curHh == 3 && ctx->slowIoObjs[63] != NULL))));
				if (sigOk) {
					int32_t *depthPtr = (int32_t*)(ctx->vmState + 4);
					int32_t *trapPtr  = (int32_t*)(ctx->vmState + 8);
					int32_t nextDepth = (*depthPtr) + 1;
					if (nextDepth > 64 || ctx->cDepth >= 66) {
						*(int32_t*)(ctx->vmState + 0) += site->refund;
						*trapPtr = 2;
						*(int32_t*)(ctx->vmState + 12) = site->pc;
						return 2;
					}
					int32_t *nextRi    = ctx->ri    + caller->numIntRegs;
					double  *nextRf    = ctx->rf    + caller->numFloatRegs;
					void   **nextRp    = ctx->rp    + caller->numPtrRegs;
					int32_t *nextRvTag = ctx->rvTag + caller->numValRegs;
					double  *nextRvNum = ctx->rvNum + caller->numValRegs;
					void   **nextRvObj = ctx->rvObj + caller->numValRegs;
					if ((nextRi - ctx->poolI) + callee->numIntRegs >= REG_POOL_CAP ||
					    (nextRf - ctx->poolF) + callee->numFloatRegs >= REG_POOL_CAP ||
					    (nextRp - ctx->objPoolBase) + callee->numPtrRegs >= REG_POOL_CAP ||
					    (nextRvTag - ctx->poolVTag) + callee->numValRegs >= REG_POOL_CAP) {
						*(int32_t*)(ctx->vmState + 0) += site->refund;
						*trapPtr = 2;
						*(int32_t*)(ctx->vmState + 12) = site->pc;
						return 2;
					}

					int pI = 0, pF = 0, pP = 0, pV = 0;
					bool allCoerced = true;
					/* Fast-path for 0..3 scalar (int/Number) args calling Typed SLJIT methods */
					if (!callee->isWholeMethod && callee->numPtrRegs == 0 && argCnt == callee->paramCount && argCnt <= 3) {
						bool fastOk = true;
						for (int i = 0; i < argCnt; i++) {
							int pk = callee->paramKinds[i];
							int32_t enc = caller->callArgsFlat[argOff + i];
							int ak = (enc >> 16) & 0xFF;
							int ar = enc & 0xFFFF;
							if (pk == 2) {
								if (ak == 2 || ak == 4) { nextRi[pI++] = ctx->ri[ar]; continue; }
								if ((ak == 13 || ak == 0) && ctx->rvTag[ar] == AVM2_TAG_INT) { nextRi[pI++] = (int32_t)ctx->rvNum[ar]; continue; }
							} else if (pk == 3) {
								if (ak == 3) { nextRf[pF++] = ctx->rf[ar]; continue; }
								if (ak == 2 || ak == 4) { nextRf[pF++] = (double)ctx->ri[ar]; continue; }
								if ((ak == 13 || ak == 0) && (ctx->rvTag[ar] == AVM2_TAG_INT || ctx->rvTag[ar] == AVM2_TAG_FLOAT)) { nextRf[pF++] = ctx->rvNum[ar]; continue; }
							}
							fastOk = false;
							break;
						}
						if (!fastOk) { pI = 0; pF = 0; goto generic_call_marshal; }
					} else {
generic_call_marshal:
					for (int i = 0; i < callee->paramCount; i++) {
						int32_t aT;
						double aN;
						void *aO;
						if (i < argCnt) {
							extract_flat_arg_val(ctx, caller->callArgsFlat[argOff + i], &aT, &aN, &aO);
						} else {
							aT = callee->optDefTags[i];
							aN = callee->optDefNums[i];
							int oIdx = callee->optDefObjIdx[i];
							aO = (aT == AVM2_TAG_OBJ && oIdx >= 0 && tBundle->pinnedObjs != NULL)
								? hl_aptr(tBundle->pinnedObjs, void*)[callee->objConstBase + oIdx] : NULL;
						}
						if (!marshal_one_arg_to_callee(tBundle, callee, i, aT, aN, aO, nextRi, &pI, nextRf, &pF, nextRp, &pP, nextRvTag, nextRvNum, nextRvObj, &pV)) {
							allCoerced = false;
							break;
						}
					}
					}
					if (allCoerced) {
						if (callee->isWholeMethod) {
							for (int z = pV; z < callee->numLocalValRegs; z++) {
								nextRvTag[z] = AVM2_TAG_UNDEFINED;
								nextRvNum[z] = 0.0;
								nextRvObj[z] = NULL;
							}
						} else {
							for (int z = pI; z < callee->numLocalIntRegs; z++) nextRi[z] = 0;
							for (int z = pF; z < callee->numLocalFloatRegs; z++) nextRf[z] = 0.0;
							for (int z = pP; z < callee->numPtrRegs; z++) nextRp[z] = NULL;
						}

						int32_t *savedRi = ctx->ri;
						double  *savedRf = ctx->rf;
						void   **savedRp = ctx->rp;
						int32_t *savedRvTag = ctx->rvTag;
						double  *savedRvNum = ctx->rvNum;
						void   **savedRvObj = ctx->rvObj;
						void    *savedThis  = ctx->thisObj;
						int32_t *savedTags  = ctx->slotTags;
						double  *savedNums  = ctx->slotNums;
						void   **savedObjs  = ctx->slotObjs;

						ctx->cFrames[ctx->cDepth - 1].curPc = site->pc;
						int subIdx = ctx->cDepth++;
						ctx->cFrames[subIdx].receiver    = rObj;
						ctx->cFrames[subIdx].unitIndex   = callee->unitIndex;
						ctx->cFrames[subIdx].methodIndex = callee->abcMethodIndex;
						ctx->cFrames[subIdx].curPc       = 0;

						ctx->ri       = nextRi;
						ctx->rf       = nextRf;
						ctx->rp       = nextRp;
						ctx->rvTag    = nextRvTag;
						ctx->rvNum    = nextRvNum;
						ctx->rvObj    = nextRvObj;
						ctx->thisObj  = rObj;
						ctx->slotTags = tHdr->slotTags;
						ctx->slotNums = tHdr->slotNums;
						ctx->slotObjs = tHdr->slotObjs;
						ctx->bundle   = tBundle;
						*depthPtr     = nextDepth;

						ctx->wholeCallHits++;
						sljit_sw subTrap = callee->fn(ctx);

						*depthPtr     = nextDepth - 1;
						ctx->cDepth--;
						if (callee->numPtrRegs > 0)
							memset(nextRp, 0, (size_t)callee->numPtrRegs * sizeof(void*));
						if (callee->numValRegs > 0)
							memset(nextRvObj, 0, (size_t)callee->numValRegs * sizeof(void*));

						ctx->ri       = savedRi;
						ctx->rf       = savedRf;
						ctx->rp       = savedRp;
						ctx->rvTag    = savedRvTag;
						ctx->rvNum    = savedRvNum;
						ctx->rvObj    = savedRvObj;
						ctx->thisObj  = savedThis;
						ctx->slotTags = savedTags;
						ctx->slotNums = savedNums;
						ctx->slotObjs = savedObjs;
						ctx->bundle   = callerBundle;

						if (callee->writesAnySlot || tHdr->dirtyFlag) {
							tHdr->dirtyFlag = 0;
							bump_obj_dirty_c(ctx, rObj);
						}

						if (subTrap != 0 || *trapPtr != 0) {
							if (*trapPtr == 0) *trapPtr = (int32_t)subTrap;
							*(int32_t*)(ctx->vmState + 0) += site->refund;
							return *trapPtr;
						}

						int outTag;
						double outNum = 0.0;
						void *outObj = NULL;
						if (callee->retKind == 13) { /* Whole-Method JDyn return */
							outTag = *(int32_t*)(ctx->vmState + 24);
							outNum = *(double*)(ctx->vmState + 16);
							outObj = outTag == AVM2_TAG_OBJ ? ctx->retObj : NULL;
						} else if (callee->retKind == 12) { /* JObj */
							if (ctx->retObj != NULL) {
								outTag = AVM2_TAG_OBJ;
								outObj = ctx->retObj;
							} else {
								outTag = AVM2_TAG_NULL;
							}
						} else if (callee->retKind == 1) { /* JVoid */
							outTag = AVM2_TAG_NULL;
						} else if (callee->retKind == 3) { /* JFloat */
							outTag = callee->retTag;
							outNum = *(double*)(ctx->vmState + 16);
						} else { /* JInt / JBool */
							outTag = callee->retTag;
							outNum = *(double*)(ctx->vmState + 16);
						}
						store_call_return_to_dst(ctx, dstReg, dstKind, outTag, outNum, outObj);
						return 0;
					}
				}
			}
		}
	}

whole_slow_call_dispatch:
	/* 2. Slow-path call via Haxe bridge (populates WholeCallWay on cacheable AS3 targets!) */
	if (argCnt > 28) {
		*(int32_t*)(ctx->vmState + 0) += site->refund;
		*(int32_t*)(ctx->vmState + 8) = 2;
		return 2;
	}
	*(int32_t*)(ctx->vmState + 48) = rTag;
	*(double*)(ctx->vmState + 56)  = rNum;
	ctx->slowIoObjs[1]             = rObj;
	*(int32_t*)(ctx->vmState + 72) = argCnt;
	int32_t *aTags = (int32_t*)(ctx->vmState + 128);
	double  *aNums = (double*)(ctx->vmState + 256);
	for (int i = 0; i < argCnt; i++) {
		extract_flat_arg_val(ctx, caller->callArgsFlat[argOff + i], &aTags[i], &aNums[i], &ctx->slowIoObjs[3 + i]);
	}
	sljit_sw tr = call_whole_slow_host(ctx, WSLOW_CALL_PROP, callerId, metaSiteIdx, site->siteKind, site->pc, site->refund);
	if (tr != 0) return tr;
	int outTag = *(int32_t*)(ctx->vmState + 48);
	double outNum = *(double*)(ctx->vmState + 56);
	void *outObj = outTag == AVM2_TAG_OBJ ? ctx->slowIoObjs[0] : NULL;
	store_call_return_to_dst(ctx, dstReg, dstKind, outTag, outNum, outObj);
	return 0;
}

#endif /* AVM2_WHOLE_H */
