// Rewrites meshopt-compressed, quantized glTF files as plain glTF that Godot and Blender can read.
const path = require("path");
const mods = path.join(process.argv[2], "node_modules");
const { NodeIO } = require(path.join(mods, "@gltf-transform/core"));
const { ALL_EXTENSIONS } = require(path.join(mods, "@gltf-transform/extensions"));
const { dequantize } = require(path.join(mods, "@gltf-transform/functions"));
const { MeshoptDecoder } = require(path.join(mods, "meshoptimizer"));
(async () => {
	await MeshoptDecoder.ready;
	const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.decoder": MeshoptDecoder });
	for (const file of process.argv.slice(4)) {
		const doc = await io.read(file);
		await doc.transform(dequantize());
		for (const ext of doc.getRoot().listExtensionsUsed()) {
			if (["EXT_meshopt_compression", "KHR_mesh_quantization"].includes(ext.extensionName)) ext.dispose();
		}
		const out = path.join(process.argv[3], path.basename(file));
		await io.write(out, doc);
		console.log("ok", path.basename(file), doc.getRoot().listAnimations().map((a) => a.getName()).join(","));
	}
})().catch((e) => { console.error(e); process.exit(1); });
