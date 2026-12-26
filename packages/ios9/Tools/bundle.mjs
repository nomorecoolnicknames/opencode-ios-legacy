// Run from packages/ios9. Build from the checked-out OpenCode SDK, not a remote service.
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync } from "node:fs"
import { resolve, dirname } from "node:path"
import { createRequire } from "node:module"

const dir = resolve(process.env.OC9_BUILD || "build")
const deps = resolve(dir, "deps/node_modules")
const esbuild = createRequire(import.meta.url)(resolve(deps, "esbuild"))
const read = (file) => readFileSync(file, "utf8")
const models = JSON.parse(read("../core/src/models-dev/snapshot.txt"))
const sdk = resolve("../ai/src")
const routes = new Set(["openai-compatible", "openai-compatible/responses", "anthropic-compatible", "google", "openai/responses"])
const providers = []
const excluded = new Set(["github-copilot","github-copilot-enterprise","openai-chatgpt","google-vertex","amazon-bedrock","azure","azure-cognitive-services","sap-ai-core"])
const types = ["responses","messages","generate-content","chat-completions"]
for (const entry of Object.values(models)) {
  if (excluded.has(entry.id)) continue
  const rows = []
  const endpoints = []
  for (const m of Object.values(entry.models)) {
    if (m.type !== "chat" || !m.capabilities.tools?.supported || m.status === "deprecated") continue
    for (const [type, spec] of Object.entries(m.api)) {
      if (!types.includes(type)) continue
      const base = spec.base_url
      if (!base || base.includes("$") || base.includes("{") || !base.startsWith("https://")) continue
      const adapter = spec.sdk?.opencodeai?.split("/providers/")[1]
      if (!adapter || !/^[a-z0-9-]+(\/[a-z0-9-]+)?$/.test(adapter)) continue
      if (/^(google-vertex|amazon-bedrock|cloudflare|azure)/.test(adapter)) continue
      if (!existsSync(resolve(sdk, "providers", adapter + ".ts"))) continue
      routes.add(adapter)
      let index = endpoints.findIndex((e) => e.adapter === adapter && e.base === base)
      if (index < 0) index = endpoints.push({adapter, base}) - 1
      rows.push([m.id, index, m.limit?.output || 4096])
      break
    }
  }
  if (rows.length) providers.push({ id:entry.id, name:entry.name, endpoints, rows })
}
const order = ["opencode", "openai", "anthropic", "google", "openrouter", "deepseek", "opencode-go", "groq", "xai", "mistral"]
providers.sort((a,b) => (order.indexOf(a.id)+1 || 99) - (order.indexOf(b.id)+1 || 99) || a.name.localeCompare(b.name))
for (const [id,name,adapter] of [
  ["local","OpenAI compatible","openai-compatible"],
  ["custom-responses","Responses compatible","openai-compatible/responses"],
  ["custom-messages","Anthropic compatible","anthropic-compatible"],
]) {
  providers.push({id,name,custom:true,endpoints:[{adapter,base:""}],rows:[]})
}
const generated = "export default {" + [...routes].map(id =>
  JSON.stringify(id)+":require("+JSON.stringify(resolve(sdk,"providers",id+".ts"))+").model"
).join(",")+"}"
mkdirSync("Resources", {recursive:true})
writeFileSync("Resources/catalog.generated.json",JSON.stringify(providers))
const bundle = await esbuild.build({
  entryPoints:["Engine/main.js"], bundle:true, platform:"browser", target:"es2022",
  treeShaking:true, minify:true, charset:"utf8", legalComments:"eof", metafile:true,
  nodePaths:[deps], outfile:resolve(dir,"engine.js"), tsconfigRaw:{compilerOptions:{target:"ES2022"}}, external:["node:*"],
  alias:{"node:buffer":"buffer/","@opencode/ai":resolve(sdk,"index.ts")},
  plugins:[{name:"model-registry",setup(build){
    build.onResolve({filter:/^oc9-registry$/},()=>({path:"registry",namespace:"oc9"}))
    build.onLoad({filter:/.*/,namespace:"oc9"},()=>({contents:generated,loader:"js",resolveDir:process.cwd()}))
  }}],
})
const notices=new Map([["OpenCode",read("../../LICENSE")],["QuickJS-NG",read("Vendor/QuickJS/LICENSE")]])
for(const input of Object.keys(bundle.metafile.inputs)) {
  if(!input.includes("node_modules/")) continue
  let base=dirname(resolve(input))
  while(base!==deps&&base!==dirname(base)){
    if(existsSync(base+"/package.json")){
      const pkg=JSON.parse(read(base+"/package.json"))
      if(pkg.name&&!notices.has(pkg.name)){
        const license=readdirSync(base).find(n=>/^licen[cs]e(\.(md|txt))?$/i.test(n))
        notices.set(pkg.name,license?read(base+"/"+license):pkg.license||pkg.name)
      }
    }
    base=dirname(base)
  }
}
writeFileSync("Resources/Notices.generated.txt",[...notices].map(([key,v])=>key+"\n"+v).join("\n\n"))
console.log("OpenCode SDK",JSON.parse(read("../ai/package.json")).version,"adapters",routes.size,
            "catalogue providers",providers.filter(p=>!p.custom).length,"tool models",providers.reduce((n,p)=>n+p.rows.length,0))
console.log([...routes].sort().join(" "))

const page = read("Web/index.html").replace("<!--WORDMARK-->", () => read("../../.github/assets/logo-ornate-dark.svg"))
const styles = read("Web/style.css")
const studio = read("Web/studio.js")
const render = (css, js) => page.replace("/*STUDIO_STYLE*/", () => css).replace("/*STUDIO_JS*/", () => js)
writeFileSync("Resources/Studio.generated.html", render(styles, studio))
if (process.env.OC9_BUILD_IOS6 === "1") {
  const legacy = render(styles + "\n" + read("Web/ios6.css"), read("Web/ios6.js") + "\n</script>\n<script>\n" + studio)
  writeFileSync(resolve(dir, "Studio6.generated.html"), legacy)
}
