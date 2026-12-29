package swf.avm2.macros;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.Type;
import sys.io.File;

private typedef Binding = {
	var kind:String;
	var name:String;
	var handler:Null<Expr>;
	var options:Array<String>;
	var pos:Position;
}

/** Only explicitly listed Haxe providers participate. SWF declarations cannot supply host targets. */
class NativeBindingBuilder {
	static function shortName(name:String):String
		return name.substr(name.lastIndexOf(".") + 1);

	static function scan(metadata:Metadata, handler:Null<Expr>, rows:Array<Binding>) {
		for (meta in metadata) {
			if (!StringTools.startsWith(meta.name, ":avm2")) continue;
			var p = meta.pos;
			var args = [for (i => param in meta.params) switch (param.expr) {
				case EConst(CString(s, _)): s;
				case EConst(CInt(n, _)) if (i == 1 && (meta.name == ":avm2Function" || meta.name == ":avm2Method")): n;
				default: Context.error("Invalid AVM2 declaration literal", param.pos);
			}];
			function add(kind:String, name:String, ?options:Array<String>) {
				if (!~/^[a-zA-Z_]\w*(\.[a-zA-Z_]\w*)+$/.match(name)
					&& !(kind == "factory" && ~/^[a-zA-Z_]\w*$/.match(name)))
					Context.error('Invalid AVM2 name "$name"', p);
				rows.push({kind:kind, name:name, handler:handler, options:options == null ? [] : options, pos:p});
			}
			function expect(min:Int, max:Int, ?needsHandler:Bool) {
				if (args.length < min || args.length > max) Context.error('Invalid arguments for @' + meta.name, p);
				if (needsHandler != null && needsHandler != (handler != null))
					Context.error('@' + meta.name + (needsHandler ? " requires a static function" : " belongs on a class"), p);
			}
			switch (meta.name) {
				case ":avm2String":
					expect(2, 2, false);
					if (~/[\r\n\t]/.match(args[1])) Context.error("Invalid constant literal", p);
					add("string", args[0], [args[1]]);
				case ":avm2Aliases":
					expect(2, 256, false);
					for (name in args.slice(1)) add("alias", args[0] + "." + name);
				case ":avm2Peer":
					expect(2, 2);
					if (!~/^PK_[A-Z_]+$/.match(args[1])) Context.error("Invalid UI peer kind", p);
					add("peer", args[0], args.slice(1));
				case ":avm2Event":
					expect(1, 2);
					add("event", "flash.events." + args[0], args.slice(1));
				case ":avm2Filter":
					expect(1, 2);
					add("filter", "flash.filters." + args[0], args.slice(1));
				case ":avm2Function", ":avm2Method":
					expect(1, 2, true);
					if (args.length == 2 && (!~/^\d{1,5}$/.match(args[1]) || Std.parseInt(args[1]) > 65535))
						Context.error("Invalid AS3 arity or method index", p);
					add(meta.name == ":avm2Function" ? "function" : "method", args[0], args.slice(1));
				case ":avm2Factory", ":avm2HostFactory", ":avm2Static", ":avm2Value", ":avm2Getter":
					expect(1, 1, true);
					var tag = meta.name.substr(5);
					add(tag.charAt(0).toLowerCase() + tag.substr(1), args[0]);
				default: Context.error("Unknown AVM2 binding annotation @" + meta.name, p);
			}
		}
	}

	static function collect(providers:Array<String>, fields:Array<Field>):Array<Binding> {
		var rows:Array<Binding> = [];
		scan(Context.getLocalClass().get().meta.get(), null, rows);
		for (f in fields) {
			if (f.meta == null || !Lambda.exists(f.meta, m -> StringTools.startsWith(m.name, ":avm2"))) continue;
			if (!f.access.contains(AStatic) || !f.kind.match(FFun(_)))
				Context.error("AVM2 handlers must be static functions", f.pos);
			scan(f.meta, macro $i{f.name}, rows);
		}
		for (provider in providers) {
			var cls = switch Context.getType(provider) {
				case TInst(ref, _): ref.get();
				default: Context.error("Expected a binding provider class", Context.currentPos());
			}
			// Metadata changes also invalidate the table when using a compilation server.
			Context.registerModuleDependency(Context.getLocalModule(), Context.getPosInfos(cls.pos).file);
			scan(cls.meta.get(), null, rows);
			for (f in cls.fields.get()) for (m in f.meta.get())
				if (StringTools.startsWith(m.name, ":avm2")) Context.error("AVM2 handlers must be static functions", m.pos);
			for (f in cls.statics.get()) {
				var meta = f.meta.get();
				if (!Lambda.exists(meta, m -> StringTools.startsWith(m.name, ":avm2"))) continue;
				if (!f.isPublic || !f.kind.match(FMethod(_))) Context.error("Expected a public static function", f.pos);
				scan(meta, macro $p{provider.split(".").concat([f.name])}, rows);
			}
		}
		rows.sort((a, b) -> a.name == b.name ? Reflect.compare(a.kind, b.kind) : Reflect.compare(a.name, b.name));
		return rows;
	}

	static function validate(rows:Array<Binding>) {
		var types = new Map<String, Bool>();
		var names = new Map<String, String>();
		var aliases = new Map<String, String>();
		for (row in rows) {
			var name = row.name;
			var key = row.kind == "method" ? "instance:" + name : name;
			if (names.exists(key)) Context.error("Duplicate AVM2 binding " + name, row.pos);
			names.set(key, row.kind);
			if (isMember(row.kind)) continue;
			var short = shortName(name);
			if (aliases.exists(short)) Context.error('Ambiguous AVM2 alias $short for ' + aliases.get(short) + ' and $name', row.pos);
			aliases.set(short, name);
			if (row.kind != "function") types.set(name, true);
		}
		for (row in rows) {
			if (isMember(row.kind)) {
				var owner = row.name.substr(0, row.name.lastIndexOf("."));
				if (!types.exists(owner)) Context.error('Unknown AVM2 member owner $owner', row.pos);
				if (row.kind == "method" && names.get(owner) != "factory")
					Context.error("Lazy methods require a record factory for " + owner, row.pos);
			}
			if (row.kind == "event" && row.options.length != 0 && names.get("flash.events." + row.options[0]) != "event")
				Context.error("Unknown AVM2 base event " + row.options[0], row.pos);
		}
	}

	static inline function isMember(kind:String):Bool
		return kind == "string" || kind == "getter" || kind == "static" || kind == "value" || kind == "method";

	static function descriptor(row:Binding, id:Int, members:Array<Binding>):Expr {
		var name = row.name;
		var short = shortName(name);
		var handler = row.handler == null ? macro null : row.handler;
		var kind = macro null, init = macro null, factory = macro null;
		switch (row.kind) {
			case "peer":
				kind = macro $p{["UiPeerKind",row.options[0]]};
				init = handler;
			case "event":
				var tags:Array<String> = [];
				if (row.options.length > 0) tags = [row.options[0], "flash.events." + row.options[0]];
				if (short != "Event") tags = tags.concat([short, name]);
				var extra = tags.length == 0 ? macro null : macro $v{tags};
				factory = macro (rt, a) -> SwfAvm2Events.create(rt, a, $extra, $handler);
			case "filter":
				var type = row.options.length > 0 ? row.options[0] : name;
				factory = macro withHost($v{name}, (rt, a) -> SwfAvm2Filters.create(rt, a, $v{short}, $v{name}, $v{type}, $handler));
			case "hostFactory": factory = macro withHost($v{name}, $handler);
			case "factory": factory = handler;
			case "alias":
			default: Context.error("Invalid AVM2 descriptor " + row.kind, row.pos);
		}
		var statics = macro null, getters = macro null;
		if (members != null) {
			var pairs = [], methods = [], dynamicValues = [];
			for (m in members) {
				var call = m.handler;
				if (m.kind == "getter") {
					dynamicValues.push(macro $v{shortName(m.name)} => $call);
					continue;
				}
				if (m.kind == "string") {
					pairs.push(macro $v{shortName(m.name)} => (rt -> $v{m.options[0]}));
					continue;
				}
				if (m.kind == "method") {
					var binder = m.options.length == 0 ? call : macro (rt, rec) -> $call(rt, rec, $v{Std.parseInt(m.options[0])});
					methods.push(macro $v{shortName(m.name)} => $binder);
					continue;
				}
				var value = m.kind == "value" ? call : macro rt -> new SwfAvm2Function(
					rt, null, null, a -> $call(rt, a), 0, null, $v{"static:" + m.name});
				pairs.push(macro $v{shortName(m.name)} => $value);
			}
			if (dynamicValues.length > 0) getters = macro $a{dynamicValues};
			if (pairs.length > 0) statics = macro $a{pairs};
			if (methods.length > 0) factory = macro withMethods($factory, $a{methods});
		}
		return macro @:pos(row.pos) new SwfAvm2NativeBindings($v{id}, $v{name}, $factory, $kind, $init, $statics, $getters);
	}

	public static function build(providers:Array<String>):Array<Field> {
		var fields = Context.getBuildFields();
		var rows = collect(providers, fields);
		validate(rows);
		var members:Map<String, Array<Binding>> = new Map();
		for (row in rows) if (isMember(row.kind)) {
			var owner = row.name.substr(0, row.name.lastIndexOf("."));
			if (!members.exists(owner)) members.set(owner, []);
			members.get(owner).push(row);
		}

		var classes:Array<Expr> = [], names:Array<Expr> = [], packages:Array<Expr> = [], functions:Array<Expr> = [];
		var output = Context.definedValue("avm2_bindings_manifest");
		var manifest = ["kind\tname\tclassId\thandler\toptions"];
		for (row in rows) {
			var name = row.name, short = shortName(name);
			var id = "";
			switch (row.kind) {
				case "function":
					var key = "global:" + short, call = row.handler;
					var arity = row.options.length == 0 ? 0 : Std.parseInt(row.options[0]);
					packages.push(macro $v{name} => $v{short});
					functions.push(macro $v{key} => (rt -> new SwfAvm2Function(rt, null, null, a -> $call(rt, a), 0, null, $v{key}, $v{arity})));
				case "static", "value", "method", "string", "getter":
				default:
					var index = classes.length;
					id = Std.string(index);
					classes.push(descriptor(row, index, members.get(name)));
					names.push(macro $v{name} => descriptors[$v{index}]);
					if (name != short) names.push(macro $v{short} => descriptors[$v{index}]);
			}
			if (output != null) {
				var target = row.handler == null ? "" : new haxe.macro.Printer().printExpr(row.handler);
				var options = row.options.length > 0 ? row.options.join(",") : "-";
				manifest.push([row.kind, name, id, target, options].join("\t"));
			}
		}

		// Emit typed expressions so the ordinary Haxe typer and DCE see every native reference.
		var generated = macro class Generated {
			static final descriptors:Array<SwfAvm2NativeBindings> = $a{classes};
			static final names:Map<String, SwfAvm2NativeBindings> = $a{names};
			public static final packageFunctions:Map<String, String> = $a{packages};
			static final packageFactories:Map<String, SwfAvm2Runtime->SwfAvm2Function> = $a{functions};
		};
		if (output != null) Context.onAfterGenerate(() -> File.saveContent(output, manifest.join("\n") + "\n"));
		return fields.concat(generated.fields);
	}
}
#end
