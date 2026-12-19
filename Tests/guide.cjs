const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright')
const path = require('node:path')
const {pathToFileURL} = require('node:url')
const assert = require('node:assert/strict')
;(async()=>{
 const browser = await chromium.launch({executablePath:process.env.CHROME_BINARY,headless:true,args:['--disable-background-networking','--disable-sync','--no-first-run']})
 try {
  for (const width of [1200,390]) {
   const page = await browser.newPage({viewport:{width,height:width>900?930:844},offline:true,deviceScaleFactor:1})
   await page.goto(pathToFileURL(path.resolve("Release/安装指南.html")).toString())
   const layout = await page.evaluate(async()=>{
     await Promise.all([...document.images].map(i=>i.decode()))
     return {images:document.images.length, fullWidth:document.documentElement.scrollWidth, valid:[...document.querySelectorAll('a[href^="#"]')].every(a=>document.querySelector(a.getAttribute('href'))), answerCount:document.querySelectorAll('details').length}
   })
   console.log(width,layout)
   assert.equal(layout.images,4); assert.ok(layout.fullWidth<=width); assert.ok(layout.valid)
   await page.screenshot({path:'.build/guide-'+width+'.png'})
   await page.locator("details").evaluateAll(ds=>ds.forEach(d=>d.open=true))
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
   await page.close()
  }
 } finally { await browser.close() }
})().catch(e=>{console.error(e);process.exit(1)})
