import { useState } from 'react';
import { Search, Package, ArrowRight } from 'lucide-react';
import { searchInventory, type EbayItem } from '../ebayApi';
import { PartCard } from '../PartCard';

export function FindAPartPage({ onViewProduct }: { onViewProduct: (id: string, item?: EbayItem) => void }) {
  const [vehicle, setVehicle] = useState('');
  const [part, setPart] = useState('');
  const [items, setItems] = useState<EbayItem[]>([]);
  const [status, setStatus] = useState<'idle'|'loading'|'done'|'error'>('idle');
  const [request, setRequest] = useState(false);
  async function search() {
    if (!part.trim() || status === 'loading') return;
    setStatus('loading'); setItems([]);
    try {
      const result = await searchInventory({ q: [vehicle.trim(), part.trim()].filter(Boolean).join(' '), limit: 48 });
      setItems(result.items.filter(i => /^used$/i.test(i.condition.trim())));
      setStatus('done');
    } catch { setStatus('error'); }
  }
  return <section className="fp-section fp-anim-in" style={{paddingTop:100}}>
    <div className="fp-section-header"><span className="fp-eyebrow">Wolf Point Auto Parts</span><h2>Find used auto parts</h2><p>Search our inventory or request a used part.</p></div>
    <form onSubmit={e => { e.preventDefault(); void search(); }} style={{display:'grid',gap:12,maxWidth:760,margin:'0 auto 32px'}}>
      <label>Vehicle or VIN<input className="fp-filter-select" style={{width:'100%',padding:14}} value={vehicle} onChange={e=>setVehicle(e.target.value)} placeholder="2020 Ford F-150" /></label>
      <label>Part name or number<input className="fp-filter-select" style={{width:'100%',padding:14}} required value={part} onChange={e=>setPart(e.target.value)} placeholder="Alternator" /></label>
      <button className="fp-btn fp-btn-primary" disabled={status==='loading'}><Search size={18}/>{status==='loading'?'Searching…':'Search used parts'}</button>
    </form>
    {status==='error' && <p role="alert">Inventory unavailable. Please request a part below.</p>}
    {status==='done' && <><h3 style={{marginBottom:16}}>{items.length} matching used parts in our inventory</h3><div className="fp-parts-grid">{items.map(i=><PartCard key={i.itemId} item={i} onClick={id=>onViewProduct(id,i)}/>)}</div></>}
    <div className="fp-service-card" style={{maxWidth:760,margin:'24px auto'}}>
      <Package size={28}/><h3>Need a part we don't stock?</h3><p>Request a used part. We will confirm availability, fitment and price before purchase.</p>
      <button className="fp-btn fp-btn-outline" onClick={()=>setRequest(!request)}>{request?'Hide request form':'Request a used part'}<ArrowRight size={18}/></button>
      {request && <iframe src="/find-a-part.html" title="Used part request" style={{width:'100%',minHeight:1100,border:0}}/>}
    </div>
  </section>;
}
