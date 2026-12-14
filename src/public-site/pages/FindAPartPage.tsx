import { useState } from 'react';
import { Search, Package, ArrowRight, Camera } from 'lucide-react';
import { searchInventory, type EbayItem } from '../ebayApi';
import { PartCard } from '../PartCard';
import { decodeVin, type NhtsaVehicle } from '../../vinDecoder';

export function FindAPartPage({ onViewProduct }: { onViewProduct: (id: string, item?: EbayItem) => void }) {
  const [vin, setVin] = useState('');
  const [vehicle, setVehicle] = useState<NhtsaVehicle | null>(null);
  const [decoding, setDecoding] = useState(false);
  const [vinError, setVinError] = useState('');
  const [choices, setChoices] = useState<Record<string,string>>({});
  const [part, setPart] = useState('');
  const [items, setItems] = useState<EbayItem[]>([]);
  const [status, setStatus] = useState<'idle'|'loading'|'done'|'error'>('idle');
  const [request, setRequest] = useState(false);
  const [selected, setSelected] = useState<EbayItem | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const [scanMessage, setScanMessage] = useState('');
  const [scanning, setScanning] = useState(false);
  const [partPhoto, setPartPhoto] = useState('');
  const [condition, setCondition] = useState<'all'|'new'|'used'>('all');
  const [sort, setSort] = useState<'total'|'price'|'free'|'match'>('total');
  function shipping(item: EbayItem): number {
    const costs = (item.shippingOptions || []).flatMap(o => {
      const v = o?.shippingCost?.value;
      return v != null && String(v).trim() !== '' && o.shippingCost.currency === item.currency && Number.isFinite(Number(v)) && Number(v)>=0 ? [Number(v)] : [];
    });
    return costs.length ? Math.min(...costs) : Infinity;
  }
  const price = (i: EbayItem) => i.price !== null && i.price.trim() !== '' && Number.isFinite(Number(i.price)) && Number(i.price)>=0 ? Number(i.price) : Infinity;
  const visibleItems = [...items].filter(i=>(condition==='all'||i.condition.toLowerCase().trim()===condition)&&(sort!=='free'||shipping(i)===0)).sort((a,b)=>{
    if(sort==='match') return 0;
    if(sort==='price'||sort==='free') return price(a)-price(b);
    return (price(a)+shipping(a))-(price(b)+shipping(b));
  });
  async function scanVin(file: File) {
    setScanning(true); setScanMessage('');
    try {
      if (!file.type.startsWith('image/') || file.size > 12*1024*1024) throw new Error('Choose an image under 12 MB.');
      type Detector = { detect: (image: ImageBitmap) => Promise<{rawValue:string}[]> };
      const BarcodeDetector = (window as unknown as {BarcodeDetector?: new () => Detector}).BarcodeDetector;
      if (!BarcodeDetector) throw new Error('Barcode scanning is unavailable on this browser. Enter the VIN manually.');
      const bitmap = await createImageBitmap(file);
      try {
        const results = await new BarcodeDetector().detect(bitmap);
        const candidates = [...new Set(results.map(x=>x.rawValue.trim().toUpperCase()).filter(x=>/^[A-HJ-NPR-Z0-9]{17}$/.test(x)))];
        if (candidates.length !== 1) throw new Error('No unique VIN barcode found. Enter the VIN manually.');
        setVin(candidates[0]); setVehicle(null); setChoices({}); setSelected(null); setConfirmed(false); setItems([]); setStatus('idle'); setVinError('');
        setScanMessage('Check the scanned VIN, then select Decode VIN.');
      } finally { bitmap.close(); }
    } catch(e) { setScanMessage(e instanceof Error ? e.message : 'Unable to scan VIN.'); }
    finally { setScanning(false); }
  }
  function previewPart(file: File) {
    if (!file.type.startsWith('image/') || file.size > 12*1024*1024) { setScanMessage('Choose an image under 12 MB.'); return; }
    const reader = new FileReader();
    reader.onload = ()=>{ if(typeof reader.result==='string') setPartPhoto(reader.result); };
    reader.readAsDataURL(file);
  }
  const missing = (v: string) => !v || v === 'N/A' || v === 'Base';
  const fields = vehicle ? [
    { key:'engine', label:'Engine', value:vehicle.engine, options:[] },
    { key:'trim', label:'Trim', value:vehicle.trim, options:[] },
    { key:'transmission', label:'Transmission', value:vehicle.transmission, options:['Automatic','Manual','CVT'] },
    { key:'driveType', label:'Drivetrain', value:vehicle.driveType, options:['FWD','RWD','AWD','4WD'] },
    ...(/pickup/i.test(vehicle.bodyStyle) ? [
      {key:'cabConfig',label:'Cab',value:vehicle.cabConfig,options:['Regular cab','Extended cab','Crew cab']},
      {key:'bedLength',label:'Bed length',value:vehicle.bedLength,options:['Short bed','Standard bed','Long bed']}
    ] : [])
  ] : [];
  const partFields = [
    ...(/headlight|headlamp/i.test(part) ? [{key:'lighting',label:'Headlight type',options:['Halogen','LED','HID']},{key:'side',label:'Side',options:['Left (driver)','Right (passenger)']}] : []),
    ...(/mirror/i.test(part) ? [{key:'side',label:'Side',options:['Left (driver)','Right (passenger)']},{key:'mirrorHeat',label:'Heated mirror',options:['Yes','No']},{key:'mirrorFold',label:'Power folding',options:['Yes','No']},{key:'blindSpot',label:'Blind spot monitoring',options:['Yes','No']}] : []),
    ...(/\bdoor\b/i.test(part) && !/mirror/i.test(part) ? [{key:'doorPosition',label:'Door position',options:['Left front','Right front','Left rear','Right rear']}] : []),
    ...(/radio|infotainment/i.test(part) ? [{key:'navigation',label:'Factory navigation',options:['Yes','No']},{key:'premiumAudio',label:'Premium audio',options:['Yes','No']}] : []),
    ...(/transmission|differential|\bengine\b/i.test(part) ? [{key:'assemblyCode',label:'OEM assembly or interchange number',options:[]}] : [])
  ];
  const unresolved = fields.some(f=>missing(f.value)&&(!choices[f.key]||choices[f.key]==='unknown')) || partFields.some(f=>!choices[f.key]?.trim()||choices[f.key]==='unknown');
  async function identify() {
    if (!/^[A-HJ-NPR-Z0-9]{17}$/.test(vin)) { setVinError('Enter a valid 17-character VIN.'); return; }
    setDecoding(true); setVinError(''); setVehicle(null); setChoices({}); setSelected(null); setConfirmed(false); setItems([]); setStatus('idle');
    try { const decoded = await decodeVin(vin); if (!decoded.year) throw new Error('Model year unavailable'); setVehicle(decoded); }
    catch { setVinError('Unable to decode this VIN. Check it or request help below.'); }
    finally { setDecoding(false); }
  }
  async function search() {
    if (!vehicle || !part.trim() || status === 'loading') return;
    setStatus('loading'); setSelected(null); setConfirmed(false); setItems([]);
    try {
      const result = await searchInventory({ q: [vehicle.year, vehicle.make, vehicle.model, part.trim(), ...Object.values(choices).filter(v=>v!=='unknown')].join(' '), limit: 48, sort: 'BEST_MATCH' });
      setItems(result.items.filter(i => /^(used|new)$/i.test((i.condition || '').trim()) && i.currency === 'USD'));
      setStatus('done');
    } catch { setStatus('error'); }
  }
  return <section className="fp-section fp-anim-in" style={{paddingTop:100}}>
    <div className="fp-section-header"><span className="fp-eyebrow">Wolf Point Auto Parts</span><h2>Find auto parts</h2><p>Search our inventory or request a used part.</p></div>
    <form onSubmit={e=>{e.preventDefault();void identify();}} style={{display:'grid',gap:12,maxWidth:760,margin:'0 auto 24px'}}>
      <h3>1. Identify your vehicle</h3>
      <label>VIN<input className="fp-filter-select" style={{width:'100%',padding:14}} value={vin} maxLength={17} disabled={decoding || status==='loading'} onChange={e=>{setVin(e.target.value.toUpperCase().replace(/[^A-Z0-9]/g,''));setVehicle(null);setSelected(null);setConfirmed(false);setItems([]);setStatus('idle');setChoices({});setVinError('');}} placeholder="17-character VIN" required /></label>
      <label className="fp-btn fp-btn-outline"><Camera size={18}/> Scan VIN barcode<input type="file" accept="image/*" capture="environment" disabled={scanning||decoding||status==='loading'} onChange={e=>{const file=e.target.files?.[0];if(file)void scanVin(file);e.target.value='';}} style={{maxWidth:'100%'}}/></label>
      {scanMessage && <p role="status">{scanMessage}</p>}
      <button className="fp-btn fp-btn-primary" disabled={scanning || decoding || status==='loading'}>{decoding?'Decoding…':'Decode VIN'}</button>
      {vinError && <p role="alert">{vinError}</p>}
    </form>
    {vehicle && <form onSubmit={e=>{e.preventDefault();void search();}} style={{display:'grid',gap:12,maxWidth:760,margin:'0 auto 32px'}}>
      <div className="fp-service-card"><h3>{vehicle.year} {vehicle.make} {vehicle.model}</h3>{fields.filter(f=>!missing(f.value)).map(f=><p key={f.key}>{f.label}: {f.value}</p>)}</div>
      <h3>2. Confirm missing details</h3>
      {fields.filter(f=>missing(f.value)).map(f=><label key={f.key}>{f.label}<select className="fp-filter-select" style={{width:'100%',padding:14}} value={choices[f.key]||''} onChange={e=>{setChoices(old=>({...old,[f.key]:e.target.value}));setSelected(null);setConfirmed(false);setItems([]);setStatus('idle');}}><option value="">Select</option>{f.options.map(o=><option key={o}>{o}</option>)}<option value="unknown">Not sure — verify with shop</option></select></label>)}
      <p>Options are preliminary, not verified factory configurations. Fitment must be confirmed.</p>
      <h3>3. Find your part</h3>
      <label className="fp-btn fp-btn-outline"><Camera size={18}/> Photograph broken part<input type="file" accept="image/*" capture="environment" onChange={e=>{const file=e.target.files?.[0];if(file)previewPart(file);e.target.value='';}} style={{maxWidth:'100%'}}/></label>
      {partPhoto && <div><img src={partPhoto} alt="Your broken part" style={{maxWidth:'100%',maxHeight:240,objectFit:'contain'}}/><button type="button" className="fp-btn fp-btn-outline" onClick={()=>setPartPhoto('')}>Remove photo</button><p>Photo preview only. AI identification and photo submission are not connected yet.</p></div>}
      <label>Part name or number<input className="fp-filter-select" style={{width:'100%',padding:14}} required value={part} onChange={e=>{setPart(e.target.value);setSelected(null);setConfirmed(false);setItems([]);setStatus('idle');setChoices(old=>Object.fromEntries(Object.entries(old).filter(([key])=>fields.some(f=>f.key===key))));}} placeholder="Alternator" /></label>
      {partFields.map(f=><label key={f.key}>{f.label} *{f.options.length ? <select className="fp-filter-select" style={{width:'100%',padding:14}} value={choices[f.key]||''} onChange={e=>{setChoices(old=>({...old,[f.key]:e.target.value}));setSelected(null);setConfirmed(false);setItems([]);setStatus('idle');}}><option value="">Select</option>{f.options.map(o=><option key={o}>{o}</option>)}<option value="unknown">Not sure — request help</option></select> : <input className="fp-filter-select" style={{width:'100%',padding:14}} value={choices[f.key]||''} onChange={e=>{setChoices(old=>({...old,[f.key]:e.target.value}));setSelected(null);setConfirmed(false);setItems([]);setStatus('idle');}}/>}</label>)}
      {unresolved && <p>You can search now. Missing fitment details must be confirmed before ordering.</p>}
      <button className="fp-btn fp-btn-primary" disabled={status==='loading'}><Search size={18}/>{status==='loading'?'Searching…':'Search parts'}</button>
    </form>}
    {status==='error' && <p role="alert">Inventory unavailable. Please request a part below.</p>}
    {status==='done' && <><h3 style={{marginBottom:16}}>{visibleItems.length} parts found — fitment not verified</h3><label>Condition <select className="fp-filter-select" value={condition} onChange={e=>setCondition(e.target.value as typeof condition)}><option value="all">New and used</option><option value="new">New only</option><option value="used">Used only</option></select></label><label>Sort or filter <select className="fp-filter-select" value={sort} onChange={e=>setSort(e.target.value as typeof sort)}><option value="total">Lowest total price + shipping</option><option value="price">Lowest item price</option><option value="free">Free shipping only</option><option value="match">Best match</option></select></label><p>Shipping estimates may change by destination. Unknown shipping costs are ranked last for total price.</p><div className="fp-parts-grid">{visibleItems.map(i=><PartCard key={i.itemId} item={i} onClick={()=>{setSelected(i);setConfirmed(false);}}/>)}</div></>}
    {selected && <div role="dialog" aria-label="Confirm part fitment" className="fp-service-card" style={{maxWidth:760,margin:'24px auto',borderColor:'var(--fp-primary)'}}>
      <h3>Confirm vehicle and part</h3><p>{selected.title}</p><p>{vehicle?.year} {vehicle?.make} {vehicle?.model}</p>
      {unresolved ? <p role="alert">Please complete missing fitment details above or request shop assistance.</p> : <label><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I confirm my vehicle and selected specifications. Actual part fitment still needs verification.</label>}
      <button className="fp-btn fp-btn-primary" onClick={()=>{if(unresolved||!confirmed){setRequest(true);return;}onViewProduct(selected.itemId,selected);}}> {unresolved||!confirmed?'Request fitment assistance':'Continue to part details'}</button>
      <button className="fp-btn fp-btn-outline" onClick={()=>setSelected(null)}>Close</button>
    </div>}
    <div className="fp-service-card" style={{maxWidth:760,margin:'24px auto'}}> 
      <Package size={28}/><h3>Need a part we don't stock?</h3><p>Request a used part. We will confirm availability, fitment and price before purchase.</p>
      <button className="fp-btn fp-btn-outline" onClick={()=>setRequest(!request)}>{request?'Hide request form':'Request a used part'}<ArrowRight size={18}/></button>
      {request && <iframe src="/find-a-part.html" title="Used part request" style={{width:'100%',minHeight:1100,border:0}}/>}
    </div>
  </section>;
}
