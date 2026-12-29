package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2UiPeer.UiPeerKind;

/** Display-backed BitmapData dispatch. Mutations are visible to every Bitmap sharing the peer. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2BitmapData {
	public static function method(peer:SwfAvm2UiPeer, name:String):Null<SwfAvm2Function> {
		var owner = peer.owner, rt = owner.runtime;
		switch (name) {
			case "copyPixels":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length < 3 || peer.bmdRgba == null)
						return null;
					var srcObj = Std.downcast(args[0], SwfAvm2Object);
					var srcRect = Std.downcast(args[1], SwfAvm2Record);
					var dstPt = Std.downcast(args[2], SwfAvm2Record);
					if (srcObj == null || srcObj.uiPeer == null || srcObj.uiPeer.bmdRgba == null || srcRect == null || dstPt == null)
						return null;
					var sp = srcObj.uiPeer;
					var sx = Std.int(srcRect.gx);
					var sy = Std.int(srcRect.gy);
					var sw = Std.int(srcRect.gw);
					var sh = Std.int(srcRect.gh);
					var dx = Std.int(dstPt.gx);
					var dy = Std.int(dstPt.gy);
					var mergeAlpha = args.length > 5 ? SwfAvm2Builtins.truthy(args[5]) : false;
					for (row in 0...sh) {
						var srcY = sy + row;
						var dstY = dy + row;
						if (srcY < 0 || srcY >= sp.bmdHeight || dstY < 0 || dstY >= peer.bmdHeight)
							continue;
						for (col in 0...sw) {
							var srcX = sx + col;
							var dstX = dx + col;
							if (srcX < 0 || srcX >= sp.bmdWidth || dstX < 0 || dstX >= peer.bmdWidth)
								continue;
							var si = (srcY * sp.bmdWidth + srcX) * 4;
							var di = (dstY * peer.bmdWidth + dstX) * 4;
							var sr = sp.bmdRgba.get(si);
							var sg = sp.bmdRgba.get(si + 1);
							var sb = sp.bmdRgba.get(si + 2);
							var sa = sp.bmdRgba.get(si + 3);
							if (!mergeAlpha || sa == 255) {
								peer.bmdRgba.set(di, sr);
								peer.bmdRgba.set(di + 1, sg);
								peer.bmdRgba.set(di + 2, sb);
								peer.bmdRgba.set(di + 3, peer.bmdTransparent ? sa : 255);
							} else if (sa > 0) {
								var da = peer.bmdRgba.get(di + 3);
								var invA = 255 - sa;
								peer.bmdRgba.set(di, Std.int((sr * sa + peer.bmdRgba.get(di) * invA) / 255));
								peer.bmdRgba.set(di + 1, Std.int((sg * sa + peer.bmdRgba.get(di + 1) * invA) / 255));
								peer.bmdRgba.set(di + 2, Std.int((sb * sa + peer.bmdRgba.get(di + 2) * invA) / 255));
								peer.bmdRgba.set(di + 3, peer.bmdTransparent ? Std.int(Math.min(255, sa + (da * invA) / 255)) : 255);
							}
						}
					}
					peer.notifyBitmapUsers();
					return null;
				});
			case "fillRect":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length < 2 || peer.bmdRgba == null)
						return null;
					var rect = Std.downcast(args[0], SwfAvm2Record);
					if (rect == null)
						return null;
					var c = SwfAvm2Builtins.toInt32(args[1]);
					var fa = peer.bmdTransparent ? ((c >>> 24) & 0xFF) : 255;
					var fr = (c >>> 16) & 0xFF;
					var fg = (c >>> 8) & 0xFF;
					var fb = c & 0xFF;
					var x0 = Std.int(Math.max(0, rect.gx));
					var y0 = Std.int(Math.max(0, rect.gy));
					var x1 = Std.int(Math.min(peer.bmdWidth, rect.gx + rect.gw));
					var y1 = Std.int(Math.min(peer.bmdHeight, rect.gy + rect.gh));
					for (yy in y0...y1) {
						for (xx in x0...x1) {
							var di = (yy * peer.bmdWidth + xx) * 4;
							peer.bmdRgba.set(di, fr);
							peer.bmdRgba.set(di + 1, fg);
							peer.bmdRgba.set(di + 2, fb);
							peer.bmdRgba.set(di + 3, fa);
						}
					}
					peer.notifyBitmapUsers();
					return null;
				});
			case "draw", "drawWithQuality":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length == 0 || peer.bmdRgba == null)
						return null;
					var src = Std.downcast(args[0], SwfAvm2Object);
					var mat = args.length > 1 ? Std.downcast(args[1], SwfAvm2Record) : null;
					var sx = mat != null ? SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mat, "a")) : 1.0;
					var sy = mat != null ? SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mat, "d")) : 1.0;
					var tx = mat != null ? SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mat, "tx")) : 0.0;
					var ty = mat != null ? SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mat, "ty")) : 0.0;
					if (src != null && src.uiPeer != null) {
						if (src.uiPeer.kind == PK_TEXT && src.uiPeer.displayText != null) {
							var dt = src.uiPeer.displayText;
							peer.bmdDrawnText = {
								text: dt.text,
								color: dt.textColor,
								size: dt.fontSize,
								align: dt.align,
								width: dt.fieldWidth > 0 ? dt.fieldWidth : peer.bmdWidth,
								height: dt.fieldHeight > 0 ? dt.fieldHeight : peer.bmdHeight,
								wordWrap: dt.wordWrap,
								tx: tx,
								ty: ty
							};
							peer.notifyBitmapUsers();
							return null;
						}
						var srcBmdPeer = src.uiPeer.kind == PK_BITMAP_DATA ? src.uiPeer : (src.uiPeer.bitmapDataObj != null ? src.uiPeer.bitmapDataObj.uiPeer : null);
						if (srcBmdPeer != null && srcBmdPeer.bmdRgba != null) {
							if (sx == 0) sx = 1.0;
							if (sy == 0) sy = 1.0;
							for (dy in 0...peer.bmdHeight) {
								var srcY = Std.int((dy - ty) / sy);
								if (srcY < 0 || srcY >= srcBmdPeer.bmdHeight) continue;
								for (dx in 0...peer.bmdWidth) {
									var srcX = Std.int((dx - tx) / sx);
									if (srcX < 0 || srcX >= srcBmdPeer.bmdWidth) continue;
									var si = (srcY * srcBmdPeer.bmdWidth + srcX) * 4;
									var di = (dy * peer.bmdWidth + dx) * 4;
									peer.bmdRgba.set(di, srcBmdPeer.bmdRgba.get(si));
									peer.bmdRgba.set(di + 1, srcBmdPeer.bmdRgba.get(si + 1));
									peer.bmdRgba.set(di + 2, srcBmdPeer.bmdRgba.get(si + 2));
									peer.bmdRgba.set(di + 3, srcBmdPeer.bmdRgba.get(si + 3));
								}
							}
							if (srcBmdPeer.bmdDrawnText != null)
								peer.bmdDrawnText = srcBmdPeer.bmdDrawnText;
							peer.notifyBitmapUsers();
						}
					}
					return null;
				});
			case "applyFilter":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length < 4)
						return null;
					var srcObj = Std.downcast(args[0], SwfAvm2Object);
					var srcRect = Std.downcast(args[1], SwfAvm2Record);
					var dstPt = Std.downcast(args[2], SwfAvm2Record);
					var flt = Std.downcast(args[3], SwfAvm2Record);
					if (srcObj != null && srcObj != owner && srcObj.uiPeer != null && peer.bmdRgba != null && srcObj.uiPeer.bmdRgba != null) {
						var sp = srcObj.uiPeer;
						var sx0 = srcRect != null ? Std.int(srcRect.gx) : 0;
						var sy0 = srcRect != null ? Std.int(srcRect.gy) : 0;
						var sw = srcRect != null ? Std.int(srcRect.gw) : sp.bmdWidth;
						var sh = srcRect != null ? Std.int(srcRect.gh) : sp.bmdHeight;
						var dx0 = dstPt != null ? Std.int(dstPt.gx) : 0;
						var dy0 = dstPt != null ? Std.int(dstPt.gy) : 0;
						for (r in 0...sh) {
							var sy = sy0 + r, dy = dy0 + r;
							if (sy < 0 || sy >= sp.bmdHeight || dy < 0 || dy >= peer.bmdHeight) continue;
							for (c in 0...sw) {
								var sx = sx0 + c, dx = dx0 + c;
								if (sx < 0 || sx >= sp.bmdWidth || dx < 0 || dx >= peer.bmdWidth) continue;
								var si = (sy * sp.bmdWidth + sx) * 4;
								var di = (dy * peer.bmdWidth + dx) * 4;
								peer.bmdRgba.set(di, sp.bmdRgba.get(si));
								peer.bmdRgba.set(di + 1, sp.bmdRgba.get(si + 1));
								peer.bmdRgba.set(di + 2, sp.bmdRgba.get(si + 2));
								peer.bmdRgba.set(di + 3, sp.bmdRgba.get(si + 3));
							}
						}
						if (sp.bmdDrawnText != null)
							peer.bmdDrawnText = sp.bmdDrawnText;
					}
					if (flt != null) {
						var fType = Std.string(flt.values.get("type") ?? "");
						if (fType == "glow" || fType == "dropShadow") {
							var gc = SwfAvm2Builtins.toInt32(flt.values.get("color") ?? 0);
							var ga = SwfAvm2UiPeer.dynNumOr(flt.values.get("alpha"), 1.0);
							var gbx = SwfAvm2UiPeer.dynNumOr(flt.values.get("blurX"), 4.0);
							var gby = SwfAvm2UiPeer.dynNumOr(flt.values.get("blurY"), 4.0);
							peer.bmdTextGlow = {color: gc, radius: Math.max(1.0, Math.max(gbx, gby)), alpha: ga};
						} else if (fType == "colorMatrix" && peer.bmdRgba != null) {
							var matArr:Array<Dynamic> = Std.isOfType(flt.values.get("values"), Array) ? cast flt.values.get("values") : null;
							if (matArr != null && matArr.length >= 20) {
								var m = [for (i in 0...20) SwfAvm2UiPeer.dynNumOr(matArr[i], 0.0)];
								var x0 = srcRect != null ? Std.int(Math.max(0, srcRect.gx)) : 0;
								var y0 = srcRect != null ? Std.int(Math.max(0, srcRect.gy)) : 0;
								var x1 = srcRect != null ? Std.int(Math.min(peer.bmdWidth, srcRect.gx + srcRect.gw)) : peer.bmdWidth;
								var y1 = srcRect != null ? Std.int(Math.min(peer.bmdHeight, srcRect.gy + srcRect.gh)) : peer.bmdHeight;
								for (yy in y0...y1) {
									for (xx in x0...x1) {
										var di = (yy * peer.bmdWidth + xx) * 4;
										var r = peer.bmdRgba.get(di), g = peer.bmdRgba.get(di + 1), b = peer.bmdRgba.get(di + 2), a = peer.bmdRgba.get(di + 3);
										if (a == 0) continue;
										var nr = Std.int(Math.max(0, Math.min(255, m[0]*r + m[1]*g + m[2]*b + m[3]*a + m[4])));
										var ng = Std.int(Math.max(0, Math.min(255, m[5]*r + m[6]*g + m[7]*b + m[8]*a + m[9])));
										var nb = Std.int(Math.max(0, Math.min(255, m[10]*r + m[11]*g + m[12]*b + m[13]*a + m[14])));
										var na = peer.bmdTransparent ? Std.int(Math.max(0, Math.min(255, m[15]*r + m[16]*g + m[17]*b + m[18]*a + m[19]))) : 255;
										peer.bmdRgba.set(di, nr); peer.bmdRgba.set(di + 1, ng); peer.bmdRgba.set(di + 2, nb); peer.bmdRgba.set(di + 3, na);
									}
								}
							}
						}
					}
					peer.notifyBitmapUsers();
					return null;
				});
			case "generateFilterRect":
				return new SwfAvm2Function(rt, owner, null, args -> {
					var r = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
					return r != null ? SwfAvm2Geometry.rectangle(r.gx, r.gy, r.gw, r.gh) : SwfAvm2Geometry.rectangle(0, 0, peer.bmdWidth, peer.bmdHeight);
				});
			case "colorTransform":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length < 2 || peer.bmdRgba == null)
						return null;
					var rect = Std.downcast(args[0], SwfAvm2Record);
					var ct = Std.downcast(args[1], SwfAvm2Record);
					if (ct == null)
						return null;
					var rm = SwfAvm2UiPeer.dynNumOr(ct.values.get("redMultiplier"), 1.0);
					var gm = SwfAvm2UiPeer.dynNumOr(ct.values.get("greenMultiplier"), 1.0);
					var bm = SwfAvm2UiPeer.dynNumOr(ct.values.get("blueMultiplier"), 1.0);
					var am = SwfAvm2UiPeer.dynNumOr(ct.values.get("alphaMultiplier"), 1.0);
					var ro = SwfAvm2UiPeer.dynNumOr(ct.values.get("redOffset"), 0.0);
					var go = SwfAvm2UiPeer.dynNumOr(ct.values.get("greenOffset"), 0.0);
					var bo = SwfAvm2UiPeer.dynNumOr(ct.values.get("blueOffset"), 0.0);
					var ao = SwfAvm2UiPeer.dynNumOr(ct.values.get("alphaOffset"), 0.0);
					var x0 = rect != null ? Std.int(Math.max(0, rect.gx)) : 0;
					var y0 = rect != null ? Std.int(Math.max(0, rect.gy)) : 0;
					var x1 = rect != null ? Std.int(Math.min(peer.bmdWidth, rect.gx + rect.gw)) : peer.bmdWidth;
					var y1 = rect != null ? Std.int(Math.min(peer.bmdHeight, rect.gy + rect.gh)) : peer.bmdHeight;
					for (yy in y0...y1) {
						for (xx in x0...x1) {
							var di = (yy * peer.bmdWidth + xx) * 4;
							var a = peer.bmdRgba.get(di + 3);
							if (a == 0 && ao <= 0) continue;
							var r = Std.int(Math.max(0, Math.min(255, peer.bmdRgba.get(di) * rm + ro)));
							var g = Std.int(Math.max(0, Math.min(255, peer.bmdRgba.get(di + 1) * gm + go)));
							var b = Std.int(Math.max(0, Math.min(255, peer.bmdRgba.get(di + 2) * bm + bo)));
							var na = peer.bmdTransparent ? Std.int(Math.max(0, Math.min(255, a * am + ao))) : 255;
							peer.bmdRgba.set(di, r);
							peer.bmdRgba.set(di + 1, g);
							peer.bmdRgba.set(di + 2, b);
							peer.bmdRgba.set(di + 3, na);
						}
					}
					peer.notifyBitmapUsers();
					return null;
				});
			case "getColorBoundsRect":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (peer.bmdRgba == null || args == null || args.length < 2)
						return SwfAvm2Geometry.rectangle(0, 0, 0, 0);
					var mask = SwfAvm2Builtins.toInt32(args[0]);
					var col = SwfAvm2Builtins.toInt32(args[1]);
					var findColor = args.length > 2 ? SwfAvm2Builtins.truthy(args[2]) : true;
					var minX = peer.bmdWidth, minY = peer.bmdHeight, maxX = -1, maxY = -1;
					for (yy in 0...peer.bmdHeight) {
						for (xx in 0...peer.bmdWidth) {
							var di = (yy * peer.bmdWidth + xx) * 4;
							var argb = (peer.bmdRgba.get(di + 3) << 24) | (peer.bmdRgba.get(di) << 16) | (peer.bmdRgba.get(di + 1) << 8) | peer.bmdRgba.get(di + 2);
							var hit = ((argb & mask) == col) == findColor;
							if (hit) {
								if (xx < minX) minX = xx;
								if (yy < minY) minY = yy;
								if (xx > maxX) maxX = xx;
								if (yy > maxY) maxY = yy;
							}
						}
					}
					if (maxX < minX)
						return SwfAvm2Geometry.rectangle(0, 0, 0, 0);
					return SwfAvm2Geometry.rectangle(minX, minY, maxX - minX + 1, maxY - minY + 1);
				});
			case "clone":
				return new SwfAvm2Function(rt, owner, null, _ -> {
					var copyObj = @:privateAccess rt.allocateObject(null, null, "flash.display.BitmapData", null, false);
					var cp = new SwfAvm2UiPeer(peer.ctx, copyObj, PK_BITMAP_DATA);
					if (peer.bmdRgba != null) {
						var copyBytes = Bytes.alloc(peer.bmdRgba.length);
						copyBytes.blit(0, peer.bmdRgba, 0, peer.bmdRgba.length);
						cp.initBitmapDataRgba(peer.bmdWidth, peer.bmdHeight, copyBytes);
					} else {
						if (peer.ctx != null && peer.bmdTile != null)
							peer.ctx.retainManagedTile(peer.bmdTile);
						cp.initBitmapDataTile(peer.bmdWidth, peer.bmdHeight, peer.bmdTile);
					}
					cp.bmdTransparent = peer.bmdTransparent;
					cp.bmdDrawnText = peer.bmdDrawnText;
					cp.bmdTextGlow = peer.bmdTextGlow;
					copyObj.uiPeer = cp;
					return copyObj;
				});
			case "dispose":
				return new SwfAvm2Function(rt, owner, null, _ -> {
					if (peer.bmdTile != null && peer.ctx != null) {
						peer.ctx.releaseManagedTile(peer.bmdTile);
						peer.bmdTile = null;
					}
					peer.bmdRgba = null;
					peer.bmdDrawnText = null;
					peer.bmdTextGlow = null;
					return null;
				});
			case "getPixel", "getPixel32":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (peer.bmdRgba == null || args == null || args.length < 2) return 0;
					var px = SwfAvm2Builtins.toInt32(args[0]);
					var py = SwfAvm2Builtins.toInt32(args[1]);
					if (px < 0 || py < 0 || px >= peer.bmdWidth || py >= peer.bmdHeight) return 0;
					var idx = (py * peer.bmdWidth + px) * 4;
					var r = peer.bmdRgba.get(idx);
					var g = peer.bmdRgba.get(idx + 1);
					var b = peer.bmdRgba.get(idx + 2);
					var a = peer.bmdRgba.get(idx + 3);
					return name == "getPixel32" ? ((a << 24) | (r << 16) | (g << 8) | b) : ((r << 16) | (g << 8) | b);
				});
			case "setPixel", "setPixel32":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (peer.bmdRgba == null || args == null || args.length < 3) return null;
					var px = SwfAvm2Builtins.toInt32(args[0]);
					var py = SwfAvm2Builtins.toInt32(args[1]);
					if (px < 0 || py < 0 || px >= peer.bmdWidth || py >= peer.bmdHeight) return null;
					var c = SwfAvm2Builtins.toInt32(args[2]);
					var idx = (py * peer.bmdWidth + px) * 4;
					peer.bmdRgba.set(idx, (c >>> 16) & 0xFF);
					peer.bmdRgba.set(idx + 1, (c >>> 8) & 0xFF);
					peer.bmdRgba.set(idx + 2, c & 0xFF);
					peer.bmdRgba.set(idx + 3, peer.bmdTransparent ? (name == "setPixel32" ? ((c >>> 24) & 0xFF) : peer.bmdRgba.get(idx + 3)) : 255);
					peer.notifyBitmapUsers();
					return null;
				});
			case "noise", "perlinNoise", "paletteMap":
				return new SwfAvm2Function(rt, owner, null, _ -> null);
			case "pixelDissolve":
				return new SwfAvm2Function(rt, owner, null, _ -> 0);
			default: return SwfAvm2Pixels.method(peer, name);
		}
	}
}
