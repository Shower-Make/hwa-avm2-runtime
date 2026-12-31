/* =========================================================================
 * Exported HashLink C Primitives for HL-Style Whole-Method Native SLJIT
 * Included at the bottom of `avm2_sljit.c`.
 * ========================================================================= */

#ifndef AVM2_WHOLE_PRIMS_H
#define AVM2_WHOLE_PRIMS_H

HL_PRIM void HL_NAME(fill_obj_hdr_ext)(
	vbyte *hdrBytes,
	int vtableId,
	vbyte *tagsPtr,
	vbyte *numsPtr,
	varray *objsArr,
	int slotLen,
	int wholeVtableId,
	int objFlags,
	int shapeId,
	int dynLen,
	vbyte *dynTagsPtr,
	vbyte *dynNumsPtr,
	varray *dynObjsArr
) {
	if (!hdrBytes) return;
	Avm2ObjJitHdr *h = (Avm2ObjJitHdr*)hdrBytes;
	h->vtableId      = vtableId;
	h->dirtyFlag     = 0;
	h->slotTags      = (int32_t*)tagsPtr;
	h->slotNums      = (double*)numsPtr;
	h->slotObjs      = objsArr ? hl_aptr(objsArr, void*) : NULL;
	h->slotLen       = slotLen;
	h->wholeVtableId = wholeVtableId;
	h->objFlags      = objFlags;
	h->shapeId       = shapeId;
	h->dynLen        = dynLen;
	h->_padDyn       = 0;
	h->dynTags       = (dynLen > 0 && dynTagsPtr) ? (int32_t*)dynTagsPtr : NULL;
	h->dynNums       = (dynLen > 0 && dynNumsPtr) ? (double*)dynNumsPtr : NULL;
	h->dynObjs       = (dynLen > 0 && dynObjsArr) ? hl_aptr(dynObjsArr, void*) : NULL;
}

/*
 * samplePack: NativeArray<Dynamic> containing sample instances:
 *  [0] = SwfAvm2Object
 *  [1] = SwfAvm2Record
 *  [2] = SwfAvm2Shape (ROOT)
 *  [3] = String ("undefined")
 *  [4] = SwfMovieClipInstance
 *  [5] = MemoryDisplayNode
 *  [6] = Array<Dynamic> (dense int32)
 *  [7] = Array<Dynamic> (ArrayObj)
 *  [8] = SwfAvm2Vector (Vector.<Number>)
 *  [9] = SwfAvm2Undefined.VALUE
 *  [10]= SwfAvm2Xml sample (optional)
 *  [11]= SwfAvm2XmlList sample (optional)
 *  [12..19] = typeof strings: "undefined", "object", "boolean", "number", "string", "function", "xml", ""
 *  [20] = AbcClassInfo
 *  [21] = SwfAvm2Dictionary
 *  [22] = SwfAvm2UiPeer
 *  [23] = SwfAvm2Runtime
 */
HL_PRIM bool HL_NAME(calibrate_whole_runtime)(varray *samplePack) {
	if (g_whole_calibrated) return true;
	if (samplePack == NULL || samplePack->size < 24) return false;
	void **sp = hl_aptr(samplePack, void*);

	vdynamic *sObj   = (vdynamic*)sp[0];
	vdynamic *sRec   = (vdynamic*)sp[1];
	vdynamic *sShape = (vdynamic*)sp[2];
	vdynamic *sStr   = (vdynamic*)sp[3];
	vdynamic *sClip  = (vdynamic*)sp[4];
	vdynamic *sNode  = (vdynamic*)sp[5];
	vdynamic *sArrI  = (vdynamic*)sp[6];
	vdynamic *sArrO  = (vdynamic*)sp[7];
	vdynamic *sVec   = (vdynamic*)sp[8];
	vdynamic *sPeer  = (vdynamic*)sp[22];
	vdynamic *sRt    = (vdynamic*)sp[23];
	if (!sObj || !sRec || !sShape || !sStr || !sClip || !sNode || !sArrI || !sArrO || !sVec)
		return false;
	if (!sPeer || !sRt) return false;

	g_swf_obj_hl_type  = sObj->t;
	g_obj_icguard_off  = find_hl_field_offset(sObj, "icGuardKey");
	g_obj_clipguard_off= find_hl_field_offset(sObj, "clipGuardKey");
	g_obj_dirtygen_off = find_hl_field_offset(sObj, "dirtyGen");
	g_obj_clip_off     = find_hl_field_offset(sObj, "clip");
	g_obj_uipeer_off   = find_hl_field_offset(sObj, "uiPeer");
	g_obj_shape_off    = find_hl_field_offset(sObj, "shape");
	g_obj_dyntags_off  = find_hl_field_offset(sObj, "dynTags");
	g_obj_dynnums_off  = find_hl_field_offset(sObj, "dynNums");
	g_obj_dynobjs_off  = find_hl_field_offset(sObj, "dynObjs");
	g_obj_slottags_off = find_hl_field_offset(sObj, "slotTags");
	g_obj_slotnums_off = find_hl_field_offset(sObj, "slotNums");
	g_obj_slotobjs_off = find_hl_field_offset(sObj, "slotObjs");
	g_obj_classinfo_off   = find_hl_field_offset(sObj, "classInfo");
	g_obj_classname_off   = find_hl_field_offset(sObj, "className");
	g_obj_isstatic_off    = find_hl_field_offset(sObj, "isStaticContainer");
	g_obj_isevent_off     = find_hl_field_offset(sObj, "isEventObject");
	g_obj_runtime_off     = find_hl_field_offset(sObj, "runtime");
	g_obj_disposed_off    = find_hl_field_offset(sObj, "disposed");
	g_obj_accessors_off   = find_hl_field_offset(sObj, "hasInstanceAccessors");
	g_obj_nameslots_off   = find_hl_field_offset(sObj, "nameSlots");
	g_obj_sceneparent_off = find_hl_field_offset(sObj, "sceneParent");
	g_obj_objid_off       = find_hl_field_offset(sObj, "objId");
	if (g_obj_objid_off < 0 || g_obj_icguard_off < 0 || g_obj_clipguard_off < 0 || g_obj_dirtygen_off < 0 || g_obj_clip_off < 0 || g_obj_uipeer_off < 0 ||
	    g_obj_shape_off < 0 || g_obj_dyntags_off < 0 || g_obj_dynnums_off < 0 || g_obj_dynobjs_off < 0 ||
	    g_obj_slottags_off < 0 || g_obj_slotnums_off < 0 || g_obj_slotobjs_off < 0 ||
	    g_obj_classinfo_off < 0 || g_obj_isstatic_off < 0 || g_obj_isevent_off < 0 ||
	    g_obj_runtime_off < 0 || g_obj_disposed_off < 0 || g_obj_accessors_off < 0 || g_obj_nameslots_off < 0 ||
	    g_obj_sceneparent_off < 0)
		return false;

	g_swf_ui_peer_hl_type = sPeer->t;
	g_peer_owner_off      = find_hl_field_offset(sPeer, "owner");
	g_peer_kind_off       = find_hl_field_offset(sPeer, "kind");
	g_peer_usefast_off    = find_hl_field_offset(sPeer, "useFastUiTransform");
	g_peer_uidirty_off    = find_hl_field_offset(sPeer, "uiTransformDirty");
	g_peer_indirty_off    = find_hl_field_offset(sPeer, "inDirtyTransforms");
	g_peer_uix_off        = find_hl_field_offset(sPeer, "uiX");
	g_peer_uiy_off        = find_hl_field_offset(sPeer, "uiY");
	g_peer_uiscalex_off   = find_hl_field_offset(sPeer, "uiScaleX");
	g_peer_uiscaley_off   = find_hl_field_offset(sPeer, "uiScaleY");
	g_peer_uirot_off      = find_hl_field_offset(sPeer, "uiRotationDeg");
	g_peer_uialpha_off    = find_hl_field_offset(sPeer, "uiAlpha");
	if (g_peer_owner_off < 0 || g_peer_kind_off < 0 || g_peer_usefast_off < 0 || g_peer_uidirty_off < 0 || g_peer_indirty_off < 0 ||
	    g_peer_uix_off < 0 || g_peer_uiy_off < 0 || g_peer_uiscalex_off < 0 || g_peer_uiscaley_off < 0 ||
	    g_peer_uirot_off < 0 || g_peer_uialpha_off < 0)
		return false;

	g_swf_runtime_hl_type = sRt->t;
	g_runtime_host_off    = find_hl_field_offset(sRt, "host");
	g_runtime_global_off  = find_hl_field_offset(sRt, "global");
	g_runtime_uid_off     = find_hl_field_offset(sRt, "runtimeUid");
	if (g_runtime_host_off < 0 || g_runtime_global_off < 0 || g_runtime_uid_off < 0)
		return false;

	g_swf_rec_hl_type  = sRec->t;
	g_rec_shape_off    = find_hl_field_offset(sRec, "shape");
	g_rec_values_off   = find_hl_field_offset(sRec, "_values");
	g_rec_isevent_off  = find_hl_field_offset(sRec, "isEventRecord");
	g_rec_geomkind_off = find_hl_field_offset(sRec, "geomKind");
	g_rec_ctrlhost_off = find_hl_field_offset(sRec, "controllerHost");
	g_rec_read_off     = find_hl_field_offset(sRec, "read");
	g_rec_write_off    = find_hl_field_offset(sRec, "write");
	g_rec_icid_off     = find_hl_field_offset(sRec, "recordIcId");
	g_rec_dirtygen_off = find_hl_field_offset(sRec, "dirtyGen");
	g_rec_meta_off     = find_hl_field_offset(sRec, "_meta");
	g_rec_gx_off       = find_hl_field_offset(sRec, "gx");
	g_rec_gy_off       = find_hl_field_offset(sRec, "gy");
	g_rec_gw_off       = find_hl_field_offset(sRec, "gw");
	g_rec_gh_off       = find_hl_field_offset(sRec, "gh");
	g_rec_stag_off[0]  = find_hl_field_offset(sRec, "s0Tag");
	g_rec_stag_off[1]  = find_hl_field_offset(sRec, "s1Tag");
	g_rec_stag_off[2]  = find_hl_field_offset(sRec, "s2Tag");
	g_rec_stag_off[3]  = find_hl_field_offset(sRec, "s3Tag");
	g_rec_snum_off[0]  = find_hl_field_offset(sRec, "s0Num");
	g_rec_snum_off[1]  = find_hl_field_offset(sRec, "s1Num");
	g_rec_snum_off[2]  = find_hl_field_offset(sRec, "s2Num");
	g_rec_snum_off[3]  = find_hl_field_offset(sRec, "s3Num");
	g_rec_sobj_off[0]  = find_hl_field_offset(sRec, "s0Obj");
	g_rec_sobj_off[1]  = find_hl_field_offset(sRec, "s1Obj");
	g_rec_sobj_off[2]  = find_hl_field_offset(sRec, "s2Obj");
	g_rec_sobj_off[3]  = find_hl_field_offset(sRec, "s3Obj");
	g_rec_exttags_off  = find_hl_field_offset(sRec, "extTags");
	g_rec_extnums_off  = find_hl_field_offset(sRec, "extNums");
	g_rec_extobjs_off  = find_hl_field_offset(sRec, "extObjs");
	if (g_rec_shape_off < 0 || g_rec_values_off < 0 || g_rec_isevent_off < 0 || g_rec_geomkind_off < 0 ||
	    g_rec_ctrlhost_off < 0 || g_rec_read_off < 0 || g_rec_write_off < 0 || g_rec_icid_off < 0 ||
	    g_rec_dirtygen_off < 0 || g_rec_stag_off[0] < 0 || g_rec_stag_off[3] < 0 ||
	    g_rec_snum_off[0] < 0 || g_rec_snum_off[3] < 0 || g_rec_sobj_off[0] < 0 || g_rec_sobj_off[3] < 0)
		return false;

	g_shape_id_off       = find_hl_field_offset(sShape, "shapeId");
	g_shape_cnt_off      = find_hl_field_offset(sShape, "propCount");
	g_shape_names_off    = find_hl_field_offset(sShape, "propNames");
	g_shape_typeslot_off = find_hl_field_offset(sShape, "typeSlot");
	g_shape_tkey_off     = find_hl_field_offset(sShape, "lastTransKey");
	g_shape_tnext_off    = find_hl_field_offset(sShape, "lastTransNext");
	if (g_shape_id_off < 0 || g_shape_cnt_off < 0 || g_shape_names_off < 0 ||
	    g_shape_typeslot_off < 0 || g_shape_tkey_off < 0 || g_shape_tnext_off < 0)
		return false;

	g_hl_string_type   = sStr->t;
	g_str_bytes_off    = find_hl_field_offset(sStr, "bytes");
	g_str_len_off      = find_hl_field_offset(sStr, "length");
	if (g_str_bytes_off < 0 || g_str_len_off < 0) return false;

	g_clip_node_off    = find_hl_field_offset(sClip, "node");
	g_clip_curframe_off= find_hl_field_offset(sClip, "currentFrame");
	g_clip_frames_off  = find_hl_field_offset(sClip, "frames");
	g_clip_playing_off = find_hl_field_offset(sClip, "playing");
	g_clip_parent_off  = find_hl_field_offset(sClip, "parentClip");
	g_clip_avm2peer_off= find_hl_field_offset(sClip, "avm2Peer");
	if (g_clip_node_off < 0 || g_clip_curframe_off < 0 || g_clip_frames_off < 0 ||
	    g_clip_playing_off < 0 || g_clip_parent_off < 0 || g_clip_avm2peer_off < 0) return false;

	g_mem_node_hl_type = sNode->t;
	g_node_x_off       = find_hl_field_offset(sNode, "_x");
	g_node_y_off       = find_hl_field_offset(sNode, "_y");
	g_node_sx_off      = find_hl_field_offset(sNode, "_scaleX");
	g_node_sy_off      = find_hl_field_offset(sNode, "_scaleY");
	g_node_rot_off     = find_hl_field_offset(sNode, "_rotation");
	g_node_alpha_off   = find_hl_field_offset(sNode, "_alpha");
	g_node_vis_off     = find_hl_field_offset(sNode, "_visible");
	g_node_mat_off     = find_hl_field_offset(sNode, "localMatrix");
	g_hash_x           = hl_hash_utf8("x");
	g_hash_y           = hl_hash_utf8("y");
	if (g_node_x_off < 0 || g_node_y_off < 0 || g_node_sx_off < 0 || g_node_sy_off < 0 ||
	    g_node_rot_off < 0 || g_node_alpha_off < 0 || g_node_vis_off < 0 || g_node_mat_off < 0)
		return false;

	g_arr_dyn_type     = sArrI->t;
	g_arr_dyn_inner_off= find_hl_field_offset(sArrI, "array");
	if (g_arr_dyn_inner_off < 0) return false;

	vdynamic *innerI32 = *(vdynamic**)((uint8_t*)sArrI + g_arr_dyn_inner_off);
	vdynamic *innerObj = *(vdynamic**)((uint8_t*)sArrO + g_arr_dyn_inner_off);
	if (!innerI32 || !innerObj) return false;
	g_arr_i32_type     = innerI32->t;
	g_arr_i32_len_off  = find_hl_field_offset(innerI32, "length");
	g_arr_i32_bytes_off= find_hl_field_offset(innerI32, "bytes");
	g_arr_obj_type     = innerObj->t;
	g_arr_obj_len_off  = find_hl_field_offset(innerObj, "length");
	g_arr_obj_arr_off  = find_hl_field_offset(innerObj, "array");
	if (g_arr_i32_len_off < 0 || g_arr_i32_bytes_off < 0 || g_arr_obj_len_off < 0 || g_arr_obj_arr_off < 0)
		return false;

	g_swf_vec_hl_type  = sVec->t;
	g_vec_isint_off    = find_hl_field_offset(sVec, "isIntVec");
	g_vec_isnum_off    = find_hl_field_offset(sVec, "isScalarNumericVec");
	g_vec_isuint_off   = find_hl_field_offset(sVec, "isUintVec");
	g_vec_intitems_off = find_hl_field_offset(sVec, "intItems");
	g_vec_fltitems_off = find_hl_field_offset(sVec, "floatItems");
	g_vec_objitems_off = find_hl_field_offset(sVec, "_objItems");
	g_vec_dirty_off    = find_hl_field_offset(sVec, "_boxedDirty");
	g_vec_fixed_off    = find_hl_field_offset(sVec, "fixed");
	g_vec_fastkind_off = find_hl_field_offset(sVec, "vecFastKind");
	g_vec_typecode_off = find_hl_field_offset(sVec, "elementTypeCode");
	if (g_vec_isint_off < 0 || g_vec_isnum_off < 0 || g_vec_isuint_off < 0 ||
	    g_vec_intitems_off < 0 || g_vec_fltitems_off < 0 || g_vec_objitems_off < 0 ||
	    g_vec_dirty_off < 0 || g_vec_fastkind_off < 0 || g_vec_typecode_off < 0)
		return false;

	vdynamic *innerF64 = *(vdynamic**)((uint8_t*)sVec + g_vec_fltitems_off);
	if (!innerF64) return false;
	g_arr_f64_type     = innerF64->t;
	g_arr_f64_len_off  = find_hl_field_offset(innerF64, "length");
	g_arr_f64_bytes_off= find_hl_field_offset(innerF64, "bytes");
	if (g_arr_f64_len_off < 0 || g_arr_f64_bytes_off < 0) return false;

	g_avm2_undef_obj   = sp[9];
	if (sp[10] != NULL) g_swf_xml_hl_type     = ((vdynamic*)sp[10])->t;
	if (sp[11] != NULL) g_swf_xmllist_hl_type = ((vdynamic*)sp[11])->t;
	for (int i = 0; i < 8; i++)
		g_typeof_strs[i] = sp[12 + i];

	vdynamic *sCls = (vdynamic*)sp[20];
	if (!sCls) return false;
	g_cls_hl_type        = sCls->t;
	g_cls_maxslot_off    = find_hl_field_offset(sCls, "maxSlotId");
	g_cls_slotnames_off  = find_hl_field_offset(sCls, "slotLookupNames");
	g_cls_slotcodes_off  = find_hl_field_offset(sCls, "slotTypeCodes");
	g_cls_hasgetters_off = find_hl_field_offset(sCls, "hasInstanceGetters");
	g_cls_hassetters_off = find_hl_field_offset(sCls, "hasInstanceSetters");
	g_cls_issealed_off   = find_hl_field_offset(sCls, "isSealed");
	if (g_cls_maxslot_off < 0 || g_cls_slotnames_off < 0 || g_cls_slotcodes_off < 0 ||
	    g_cls_hasgetters_off < 0 || g_cls_hassetters_off < 0 || g_cls_issealed_off < 0)
		return false;

	vdynamic *sDict = (vdynamic*)sp[21];
	if (!sDict) return false;
	g_swf_dict_hl_type  = sDict->t;
	g_dict_keys_off     = find_hl_field_offset(sDict, "keysList");
	g_dict_vtags_off    = find_hl_field_offset(sDict, "valTags");
	g_dict_vnums_off    = find_hl_field_offset(sDict, "valNums");
	g_dict_vobjs_off    = find_hl_field_offset(sDict, "valObjs");
	g_dict_cap_off      = find_hl_field_offset(sDict, "cCap");
	g_dict_mask_off     = find_hl_field_offset(sDict, "cMask");
	g_dict_slots_off    = find_hl_field_offset(sDict, "cSlots");
	g_dict_kinds_off    = find_hl_field_offset(sDict, "cKinds");
	g_dict_hashes_off   = find_hl_field_offset(sDict, "cHashes");
	g_dict_dirtygen_off = find_hl_field_offset(sDict, "dirtyGen");
	if (g_dict_keys_off < 0 || g_dict_vtags_off < 0 || g_dict_vnums_off < 0 || g_dict_vobjs_off < 0 ||
	    g_dict_cap_off < 0 || g_dict_mask_off < 0 || g_dict_slots_off < 0 || g_dict_kinds_off < 0 ||
	    g_dict_hashes_off < 0 || g_dict_dirtygen_off < 0)
		return false;

	g_whole_calibrated = true;
	return true;
}

HL_PRIM void HL_NAME(register_whole_vtable_bundle)(int vtableId, vbyte *bundlePtr) {
	if (vtableId > 0 && vtableId < MAX_VTABLES) {
		g_whole_vtable_bundles[vtableId] = (Avm2SljitBundle*)bundlePtr;
	}
}

HL_PRIM void HL_NAME(set_bundle_pinned_objs)(vbyte *bundlePtr, varray *objsArr) {
	if (!bundlePtr) return;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (b->pinnedObjs == NULL && objsArr != NULL) {
		b->pinnedObjs = objsArr;
		hl_add_root(&b->pinnedObjs);
	} else if (b->pinnedObjs != NULL) {
		b->pinnedObjs = objsArr;
	}
}

/*
 * Compile a Whole-Method Native SLJIT method inside `bundlePtr`:
 * - `wholeMetaInts` (int32[16]):
 *    [0]=numIntRegs, [1]=numFloatRegs, [2]=numPtrRegs, [3]=numValRegs,
 *    [4]=paramCount, [5]=minArgs, [6]=retKind, [7]=retTag,
 *    [8]=numCallSites, [9]=intConstCnt, [10]=fltConstCnt, [11]=opCount,
 *    [12]=unitIndex, [13]=abcMethodIndex, [14]=writesAnySlot, [15]=numWholeSites,
 *    [16]=objConstBase, [17]=numObjConsts, [18]=receiverIsClip
 * - `paramMetaPtr`: int32[paramCount * 4] -> (paramKind, expectedVt, paramTypeCode, optDefTag) + optDefObjIdx packed
 * - `optNumsPtr`: double[paramCount]
 * - `sitesMetaPtr`: int32[numWholeSites * 8] -> [siteKind, pc, refund, namePoolIdx, clipReadCode, clipWriteCode, flags, nameObjConstIdx]
 */
HL_PRIM bool HL_NAME(compile_whole_method)(
	vbyte *bundlePtr,
	int methodId,
	vbyte *wholeMetaInts,
	vbyte *paramMetaPtr,
	vbyte *optNumsPtr,
	vbyte *sitesMetaPtr,
	vbyte *codePtr,
	vbyte *intConstsPtr,
	vbyte *floatConstsPtr,
	vbyte *callOffsetsPtr,
	vbyte *callCountsPtr,
	vbyte *callArgsFlatPtr,
	int totalCallArgs
) {
	if (!bundlePtr || !g_whole_calibrated) return false;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (methodId < 0 || methodId >= b->methodCount) return false;

	const int32_t *hdr = (const int32_t*)wholeMetaInts;
	b->wholeBundleUid = hdr[19];
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	m->isWholeMethod  = 1;
	m->numIntRegs     = hdr[0];
	m->numFloatRegs   = hdr[1];
	m->numPtrRegs     = hdr[2];
	m->numValRegs      = hdr[3];
	m->numLocalValRegs = hdr[20];
	m->paramCount     = hdr[4] > 32 ? 32 : hdr[4];
	m->minArgs        = hdr[5];
	m->retKind        = hdr[6];
	m->retTag         = hdr[7];
	m->numCallSites   = hdr[8];
	int intConstCnt   = hdr[9];
	int fltConstCnt   = hdr[10];
	int opCount       = hdr[11];
	m->unitIndex      = hdr[12];
	m->abcMethodIndex = hdr[13];
	m->writesAnySlot  = hdr[14];
	m->numWholeSites  = hdr[15];
	m->objConstBase   = hdr[16];
	m->numObjConsts   = hdr[17];
	m->receiverIsClip = hdr[18];

	if (m->paramCount > 0 && paramMetaPtr) {
		const int32_t *pm = (const int32_t*)paramMetaPtr;
		const double  *on = (const double*)optNumsPtr;
		for (int i = 0; i < m->paramCount; i++) {
			m->paramKinds[i]      = pm[i * 5 + 0];
			m->paramExpectedVt[i] = pm[i * 5 + 1];
			m->paramTypeCodes[i]  = pm[i * 5 + 2];
			m->optDefTags[i]      = pm[i * 5 + 3];
			m->optDefObjIdx[i]    = pm[i * 5 + 4];
			m->optDefNums[i]      = on ? on[i] : 0.0;
		}
	}

	if (m->numWholeSites > 0 && sitesMetaPtr) {
		m->wholeSites = (WholeSiteMeta*)calloc((size_t)m->numWholeSites, sizeof(WholeSiteMeta));
		const int32_t *sm = (const int32_t*)sitesMetaPtr;
		for (int s = 0; s < m->numWholeSites; s++) {
			WholeSiteMeta *ws = &m->wholeSites[s];
			ws->siteKind      = sm[s * 8 + 0];
			ws->pc            = sm[s * 8 + 1];
			ws->refund        = sm[s * 8 + 2];
			ws->namePoolIdx   = sm[s * 8 + 3];
			ws->clipReadCode  = sm[s * 8 + 4];
			ws->clipWriteCode = sm[s * 8 + 5];
			ws->flags         = sm[s * 8 + 6];
			int nameObjIdx    = sm[s * 8 + 7];
			ws->nameStrObj    = (nameObjIdx >= 0 && b->pinnedObjs != NULL)
				? hl_aptr(b->pinnedObjs, void*)[m->objConstBase + nameObjIdx] : NULL;
		}
	}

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
	if (m->wholeSites != NULL) {
		for (int si = 0; si < m->numWholeSites; si++) {
			if (m->wholeSites[si].lateWays != NULL)
				free(m->wholeSites[si].lateWays);
		}
		free(m->wholeSites);
		m->wholeSites = NULL;
	}
	m->ownedFloats = NULL;
	m->codeSize = 0;
	return false;
}

HL_PRIM void HL_NAME(bind_whole_prop_way)(
	vbyte *bundlePtr,
	int methodId,
	int siteIdx,
	int guardKey,
	int kind,
	int slotType,
	int expectedVt,
	int slotOrCode,
	int flags,
	vdynamic *keyGuardStr
) {
	if (!bundlePtr || guardKey <= 0 || kind <= 0) return;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (methodId < 0 || methodId >= b->methodCount) return;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	if (siteIdx < 0 || siteIdx >= m->numWholeSites || m->wholeSites == NULL) return;
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	/* Check if already bound or empty slot available; otherwise shift [0] -> [1] (2-way LRU) */
	int slot = 0;
	if (site->propWays[0].guardKey == 0 || (site->propWays[0].guardKey == guardKey &&
	    (keyGuardStr == NULL ? site->propWays[0].inlineKeyLen < 0 : way_key_matches_str(&site->propWays[0], keyGuardStr)))) {
		slot = 0;
	} else if (site->propWays[1].guardKey == 0 || (site->propWays[1].guardKey == guardKey &&
	    (keyGuardStr == NULL ? site->propWays[1].inlineKeyLen < 0 : way_key_matches_str(&site->propWays[1], keyGuardStr)))) {
		slot = 1;
	} else {
		site->propWays[1] = site->propWays[0];
		slot = 0;
	}
	WholePropWay *w = &site->propWays[slot];
	w->guardKey   = guardKey;
	w->kind       = (int16_t)kind;
	w->slotType   = (int16_t)slotType;
	w->expectedVt = (int16_t)expectedVt;
	w->flags      = (int16_t)flags;
	w->slotOrCode = slotOrCode;
	if (kind == WAY_REC_INLINE && keyGuardStr == NULL && slotOrCode >= 0 && slotOrCode < 4) {
		w->recTagOff = g_rec_stag_off[slotOrCode];
		w->recNumOff = g_rec_snum_off[slotOrCode];
		w->recObjOff = g_rec_sobj_off[slotOrCode];
	} else {
		w->recTagOff = -1;
		w->recNumOff = -1;
		w->recObjOff = -1;
	}
	if (keyGuardStr != NULL) {
		/* Allocate a small permanently owned UCS-2 copy? Wait: keyGuardStr must be GC-safe!
		 * Even better: allocate a non-GC malloc copy OR only bind when keyGuardStr is in pinnedObjs,
		 * OR store UTF-16 length + inline 16-char buffer right inside WholePropWay! */
		int32_t kLen = hl_str_len(keyGuardStr);
		if (kLen >= 0 && kLen <= 15) {
			if (kLen > 0) memcpy(w->inlineKeyChars, hl_str_ucs2(keyGuardStr), (size_t)kLen * 2);
			w->inlineKeyLen = (int16_t)kLen;
			w->keyGuard = (void*)1; /* sentinel: compare against inlineKeyChars! */
		} else {
			w->guardKey = 0;
			w->keyGuard = NULL;
			w->inlineKeyLen = -1;
		}
	} else {
		w->keyGuard = NULL;
		w->inlineKeyLen = -1;
	}
}

HL_PRIM void HL_NAME(bind_whole_call_way)(
	vbyte *bundlePtr,
	int methodId,
	int siteIdx,
	int guardKey,
	vbyte *targetBundlePtr,
	int targetMethodId,
	int isWhole,
	int expectedVmId,
	int expectedGlobalGen
) {
	if (!bundlePtr || !targetBundlePtr || guardKey <= 0 || targetMethodId < 0) return;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	Avm2SljitBundle *tb = (Avm2SljitBundle*)targetBundlePtr;
	if (!tb->isAlive || methodId < 0 || methodId >= b->methodCount) return;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	if (siteIdx < 0 || siteIdx >= m->numWholeSites || m->wholeSites == NULL) return;
	WholeSiteMeta *site = &m->wholeSites[siteIdx];

	int slot = -1;
	for (int w = 0; w < 4; w++) {
		if (site->callWays[w].guardKey == guardKey || site->callWays[w].guardKey == 0) {
			slot = w;
			break;
		}
	}
	if (slot < 0) {
		site->callWays[3] = site->callWays[2];
		site->callWays[2] = site->callWays[1];
		site->callWays[1] = site->callWays[0];
		slot = 0;
	}
	site->callWays[slot].guardKey       = guardKey;
	site->callWays[slot].targetMethodId = targetMethodId;
	site->callWays[slot].bundle         = tb;
	site->callWays[slot].isWhole           = isWhole;
	site->callWays[slot].expectedVmId      = expectedVmId;
	site->callWays[slot].expectedGlobalGen = expectedGlobalGen;
}

/*
 * Entry point from Haxe (`executeArenaMethod` or `TapeExecutor` PIC) into Whole-Method SLJIT!
 * Returns:
 *   -1 : argument coercion requires complex fallback / deopt before running (0 gas consumed!)
 *  >=0 : ran Whole-Method SLJIT (`vmState[8]` holds trap code: 0 = normal return, 1/2/4/5/6 = trap!)
 */
HL_PRIM int HL_NAME(invoke_whole)(
	vbyte *bundlePtr,
	int methodId,
	vdynamic *thisObj,
	vbyte *thisHdrPtr,
	vbyte *vmStatePtr,
	vbyte *shadowMetaPtr,
	varray *wholeGcObjsArr,
	vbyte *arenaTagsPtr,
	vbyte *arenaNumsPtr,
	varray *arenaObjsArr,
	int argBase,
	int nargs,
	int dstIdx,
	vclosure *wholeSlowFn
) {
	if (!bundlePtr || !vmStatePtr || !wholeGcObjsArr) return -1;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (!b->isAlive || methodId < 0 || methodId >= b->methodCount) return -1;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	if (!m->isWholeMethod || nargs < m->minArgs || nargs > m->paramCount)
		return -1;

	Avm2ObjJitHdr *thisHdr = (Avm2ObjJitHdr*)thisHdrPtr;
	int curTlsDepth = tls_sljit_depth;
	int wDepth = *(int32_t*)(vmStatePtr + 108);
	/* Match SwfAvm2Runtime's root buffer layout (WholeJIT ABI 3, one array per depth). */
	enum { WHOLE_DEPTH = 16, WHOLE_ROOT_SLOTS = REG_POOL_CAP, WHOLE_ROOT_STRIDE = WHOLE_ROOT_SLOTS * 2,
		WHOLE_SIO_STRIDE = 256 };
	if (curTlsDepth >= TLS_CTX_STACK_CAP || wDepth < 0 || wDepth >= WHOLE_DEPTH ||
		wholeGcObjsArr->size < WHOLE_ROOT_STRIDE + WHOLE_SIO_STRIDE) return -1;
	Avm2SljitCtx *ctx = &tls_sljit_ctx_stack[curTlsDepth];

	void **gcBase = hl_aptr(wholeGcObjsArr, void*);
	void **sIoBase = gcBase;
	void **rpBase = gcBase + WHOLE_SIO_STRIDE;
	void **rvBase = rpBase + WHOLE_ROOT_SLOTS;

	const int32_t *aTags = ((const int32_t*)arenaTagsPtr) + argBase;
	const double  *aNums = ((const double*)arenaNumsPtr) + argBase;
	void * const  *aObjs = (arenaObjsArr ? hl_aptr(arenaObjsArr, void*) : NULL) + argBase;

	int pI = 0, pF = 0, pP = 0, pV = 0;
	for (int i = 0; i < m->paramCount; i++) {
		int32_t aT;
		double aN;
		void *aO;
		if (i < nargs) {
			aT = aTags[i];
			aN = aNums[i];
			aO = (aT == AVM2_TAG_OBJ && aObjs != NULL) ? aObjs[i] : NULL;
		} else {
			aT = m->optDefTags[i];
			aN = m->optDefNums[i];
			int oIdx = m->optDefObjIdx[i];
			aO = (aT == AVM2_TAG_OBJ && oIdx >= 0 && b->pinnedObjs != NULL)
				? hl_aptr(b->pinnedObjs, void*)[m->objConstBase + oIdx] : NULL;
		}
		if (!marshal_one_arg_to_callee(b, m, i, aT, aN, aO, ctx->poolI, &pI, ctx->poolF, &pF, rpBase, &pP, ctx->poolVTag, ctx->poolVNum, rvBase, &pV)) {
			/* Clear any rpBase/rvBase pointers written during failed pre-marshal */
			if (pP > 0) memset(rpBase, 0, (size_t)pP * sizeof(void*));
			if (pV > 0) memset(rvBase, 0, (size_t)pV * sizeof(void*));
			return -1;
		}
	}

	for (int z = pV; z < m->numLocalValRegs; z++) {
		ctx->poolVTag[z] = AVM2_TAG_UNDEFINED;
		ctx->poolVNum[z] = 0.0;
		rvBase[z]        = NULL;
	}

	Avm2SljitCtx *prevActive = tls_active_ctx;
	tls_active_ctx = ctx;
	tls_sljit_depth++;

	ctx->bundle        = b;
	ctx->ri            = ctx->poolI;
	ctx->rf            = ctx->poolF;
	ctx->rp            = rpBase;
	ctx->rvTag         = ctx->poolVTag;
	ctx->rvNum         = ctx->poolVNum;
	ctx->rvObj         = rvBase;
	ctx->objPoolBase   = rpBase;
	ctx->valObjBase    = rvBase;
	ctx->slowIoObjs    = sIoBase;
	ctx->shadowMetaPtr = (uint8_t*)shadowMetaPtr;
	ctx->wholeSlowFn   = wholeSlowFn;
	ctx->wholeFieldHits= 0;
	ctx->wholeCallHits = 0;
	ctx->thisObj       = thisObj;
	ctx->slotTags      = thisHdr ? thisHdr->slotTags : NULL;
	ctx->slotNums      = thisHdr ? thisHdr->slotNums : NULL;
	ctx->slotObjs      = thisHdr ? thisHdr->slotObjs : NULL;
	ctx->retObj        = NULL;
	ctx->wroteObjSlot  = 0;
	ctx->vmState       = (uint8_t*)vmStatePtr;
	ctx->cDepth        = 1;
	ctx->cFrames[0].receiver    = thisObj;
	ctx->cFrames[0].unitIndex   = m->unitIndex;
	ctx->cFrames[0].methodIndex = m->abcMethodIndex;
	ctx->cFrames[0].curPc       = 0;

	*(int32_t*)(vmStatePtr + 8)  = 0; /* clear trap */
	*(int32_t*)(vmStatePtr + 12) = 0; /* clear faultPc */
	*(int32_t*)(vmStatePtr + 40) = 0; /* clear refMutated */

	m->fn(ctx);

	int32_t postTrap = *(int32_t*)(vmStatePtr + 8);
	if (postTrap != 0) {
		if (postTrap != 6 && shadowMetaPtr != NULL) {
			int32_t *sMeta = (int32_t*)shadowMetaPtr;
			*(int32_t*)(vmStatePtr + 76) = 1;
			sMeta[0] = m->unitIndex;
			sMeta[1] = m->abcMethodIndex;
			sMeta[2] = *(int32_t*)(vmStatePtr + 12);
			sIoBase[128] = thisObj;
		}
		int32_t nSaveLocals = *(int32_t*)(vmStatePtr + 112);
		if (nSaveLocals > 0 && postTrap != 1 && postTrap != 2) {
			if (nSaveLocals > 32) nSaveLocals = 32;
			if (nSaveLocals > m->numLocalValRegs) nSaveLocals = m->numLocalValRegs;
			int32_t *saveTags = (int32_t*)(vmStatePtr + 128);
			double  *saveNums = (double*)(vmStatePtr + 256);
			for (int li = 0; li < nSaveLocals; li++) {
				saveTags[li] = ctx->poolVTag[li];
				saveNums[li] = ctx->poolVNum[li];
				sIoBase[3 + li] = ctx->poolVTag[li] == AVM2_TAG_OBJ ? rvBase[li] : NULL;
			}
		}
	}

	if (m->numPtrRegs > 0)
		memset(rpBase, 0, (size_t)m->numPtrRegs * sizeof(void*));
	if (m->numValRegs > 0)
		memset(rvBase, 0, (size_t)m->numValRegs * sizeof(void*));

	tls_active_ctx = prevActive;
	tls_sljit_depth--;

	if (thisHdr != NULL && (m->writesAnySlot || thisHdr->dirtyFlag) && thisObj != NULL) {
		thisHdr->dirtyFlag = 0;
		bump_obj_dirty_c(ctx, thisObj);
	}
	*(int32_t*)(vmStatePtr + 44) = ctx->wholeFieldHits;
	*(int32_t*)(vmStatePtr + 104) = ctx->wholeCallHits;

	int32_t trap = *(int32_t*)(vmStatePtr + 8);
	if (trap != 0)
		return 0x100 | (trap & 0xFF);

	int outTag;
	double outNum = 0.0;
	void *outObj = NULL;
	if (m->retKind == 13) {
		outTag = *(int32_t*)(vmStatePtr + 24);
		outNum = *(double*)(vmStatePtr + 16);
		outObj = outTag == AVM2_TAG_OBJ ? ctx->retObj : NULL;
	} else if (m->retKind == 12) {
		if (ctx->retObj != NULL) {
			outTag = AVM2_TAG_OBJ;
			outObj = ctx->retObj;
		} else {
			outTag = AVM2_TAG_NULL;
		}
	} else if (m->retKind == 1) {
		outTag = AVM2_TAG_NULL;
	} else {
		outTag = m->retTag;
		outNum = *(double*)(vmStatePtr + 16);
	}

	/* Store return value in vmState[24, 16] + sIoBase[0], and optionally directly into arena dstIdx */
	*(int32_t*)(vmStatePtr + 24) = outTag;
	*(double*)(vmStatePtr + 16)  = outNum;
	sIoBase[0]                   = outObj;

	if (dstIdx >= 0) {
		int32_t *allTags = (int32_t*)arenaTagsPtr;
		double  *allNums = (double*)arenaNumsPtr;
		void   **allObjs = arenaObjsArr ? hl_aptr(arenaObjsArr, void*) : NULL;
		allTags[dstIdx] = outTag;
		allNums[dstIdx] = outNum;
		if (allObjs) allObjs[dstIdx] = outTag == AVM2_TAG_OBJ ? outObj : NULL;
	}

	return outTag & 0xF;
}

DEFINE_PRIM(_VOID, fill_obj_hdr_ext, _BYTES _I32 _BYTES _BYTES _ARR _I32 _I32 _I32 _I32 _I32 _BYTES _BYTES _ARR);
DEFINE_PRIM(_BOOL, calibrate_whole_runtime, _ARR);
DEFINE_PRIM(_VOID, register_whole_vtable_bundle, _I32 _BYTES);
DEFINE_PRIM(_VOID, set_bundle_pinned_objs, _BYTES _ARR);
DEFINE_PRIM(_BOOL, compile_whole_method, _BYTES _I32 _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _BYTES _I32);
DEFINE_PRIM(_VOID, bind_whole_prop_way, _BYTES _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _DYN);
HL_PRIM void HL_NAME(bind_whole_param_guard)(vbyte *bundlePtr, int methodId, int paramIdx, int guardKey) {
	if (!bundlePtr || guardKey <= 0 || paramIdx < 0 || paramIdx >= 32) return;
	Avm2SljitBundle *b = (Avm2SljitBundle*)bundlePtr;
	if (methodId < 0 || methodId >= b->methodCount) return;
	Avm2SljitMethodMeta *m = &b->methods[methodId];
	if (m->paramOkGuard0[paramIdx] == guardKey || m->paramOkGuard1[paramIdx] == guardKey) return;
	m->paramOkGuard1[paramIdx] = m->paramOkGuard0[paramIdx];
	m->paramOkGuard0[paramIdx] = guardKey;
}
DEFINE_PRIM(_VOID, bind_whole_param_guard, _BYTES _I32 _I32 _I32);
DEFINE_PRIM(_VOID, bind_whole_call_way, _BYTES _I32 _I32 _I32 _BYTES _I32 _I32 _I32 _I32);
DEFINE_PRIM(_I32, invoke_whole, _BYTES _I32 _DYN _BYTES _BYTES _BYTES _ARR _BYTES _BYTES _ARR _I32 _I32 _I32 _FUN(_I32, _I32 _I32 _I32 _I32));

#endif /* AVM2_WHOLE_PRIMS_H */
