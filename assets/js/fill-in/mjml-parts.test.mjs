// Run with: node assets/js/fill-in/mjml-parts.test.mjs
import { decodeText, encodeText, isSimpleText, findParts, updatePart, removePart, swapParts, addPart, countOther, getAttr } from "./mjml-parts.js"
import assert from "node:assert"
const src = `<mjml><mj-head><mj-attributes><mj-all font-family="x" /><mj-image width="10px" /></mj-attributes></mj-head><mj-body>
<mj-section><mj-column>
  <mj-text font-size="24px">Hi {{ contact.first_name }}</mj-text>
  <mj-image src="https://a/b.png?x=1&amp;y=2" alt="A &quot;b&quot;" />
  <mj-button href="https://x">Go</mj-button>
</mj-column></mj-section>
<mj-section css-class="eventletter-footer"><mj-column><mj-text>Foot <a href="{{ unsubscribe_link }}">u</a></mj-text></mj-column></mj-section>
</mj-body></mjml>`
let p = findParts(src)
assert.deepEqual(p.map(x=>x.kind),["text","image","button"])
assert.equal(p[1].src,"https://a/b.png?x=1&amp;y=2"); assert.equal(p[1].alt,'A "b"'); assert.equal(p[2].href,"https://x")
let q = {...p[0], content:"<p>New</p>"}
let out = updatePart(src,q); assert(out.includes('<mj-text font-size="24px"><p>New</p></mj-text>'))
assert.equal(out.replace('<p>New</p>','Hi {{ contact.first_name }}'),src)
out = updatePart(src,{...p[1],alt:'C "d"'}); assert(out.includes('alt="C &quot;d&quot;"')); assert(out.includes('/>'))
out = updatePart(src,{...p[2],href:"https://y",content:"Send"}); assert(out.includes('<mj-button href="https://y">Send</mj-button>'))
out = removePart(src,p[1]); assert.deepEqual(findParts(out).map(x=>x.kind),["text","button"]); assert(!out.includes("b.png"))
out = swapParts(src,p[0],p[1]); assert.deepEqual(findParts(out).map(x=>x.kind),["image","text","button"])
out = addPart(src,"button",p[0],"Label"); assert.deepEqual(findParts(out).map(x=>x.kind),["text","button","image","button"])
out = addPart(src,"text"); assert.deepEqual(findParts(out).map(x=>x.kind),["text","image","button","text"]); assert(out.indexOf("<p></p>")<out.indexOf("eventletter-footer"))
assert.equal(countOther(src),0); assert.equal(countOther(src.replace("</mj-body>","<mj-section><mj-column><mj-social/></mj-column></mj-section></mj-body>")),1)
assert.equal(findParts("<mjml><mj-body></mj-body></mjml>").length,0)
assert.equal(decodeText("Tom &amp; Jerry &lt;b&gt; &quot;x&quot;"), 'Tom & Jerry <b> "x"')
assert.equal(decodeText("<b>Go</b>"), "Go")
assert.equal(encodeText('Tom & Jerry <b>'), "Tom &amp; Jerry &lt;b&gt;")
assert.equal(decodeText(encodeText("a & b < c > d &amp; e")), "a & b < c > d &amp; e")
assert(isSimpleText("<p>Hi <strong>you</strong> <a href=\"https://x\" target=\"_blank\">link</a></p><ul><li>a</li></ul>"))
assert(isSimpleText("Plain {{ contact.first_name }} text"))
for (const bad of ["<h2>T</h2>", "<p><u>x</u></p>", "<p><s>x</s></p>", "<span style=\"color:red\">x</span>", "<p style=\"x\">x</p>", "<table></table>", "<a href=\"x\" style=\"y\">z</a>", "<div>x</div>"]) assert(!isSimpleText(bad), bad)
assert.equal(decodeText("<b>Jetzt</b> &amp; hier"), "Jetzt & hier")
assert.equal(decodeText("a<<i>>b"), "ab")
assert.equal(decodeText("1 < 2"), "1 < 2")
assert.equal(decodeText("&lt;b&gt;"), "<b>")
console.log("parts ok")
