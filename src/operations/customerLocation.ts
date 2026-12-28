type AddressLocation = {city:string;state:string;street:string;zip:string;structured:boolean};
const states = new Set('AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY AS GU MP PR VI'.split(' '));
export function parseCustomerLocation(address:string|null):AddressLocation {
  const raw=address??'';
  const m=raw.match(/^(?:(.*),\s*)?([^,\r\n]+),\s*([A-Za-z]{2})(?:\s+(\d{5}(?:-\d{4})?))?\s*$/);
  if(m&&states.has(m[3].toUpperCase())&&m[2].trim()) return {city:m[2].trim(),state:m[3].toUpperCase(),street:m[1]??'',zip:m[4]??'',structured:true};
  return {city:'',state:'',street:'',zip:'',structured:!raw.trim()};
}
export function customerLocationLabel(address:string|null):string {
  const parsed=parseCustomerLocation(address);
  return parsed.city ? [parsed.city,parsed.state].filter(Boolean).join(', ') : address?.trim()?'See more details':'Not recorded';
}
export function saveCustomerLocation(previous:string|null,raw:string,city:string,state:string):string|null {
  const old=previous??'',parsed=parseCustomerLocation(previous),nextCity=city.trim(),nextState=state.trim().toUpperCase();
  const changed=nextCity!==parsed.city||nextState!==parsed.state;
  if(raw!==old&&changed)throw Error('Choose either City / state or Full address, then save.');
  if(raw!==old)return raw.trim()?raw:null;
  if(!changed)return previous;
  if(!parsed.structured)throw Error('Use Full address under More details to update this original address.');
  if(nextState&&!states.has(nextState))throw Error('Enter a valid two-letter state abbreviation.');
  if(!nextCity&&nextState)throw Error('Enter a city for the selected state.');
  if(!nextCity&&(parsed.street||parsed.zip))throw Error('To remove the location, use Full address under More details.');
  if(parsed.zip&&!nextState)throw Error('Enter a state or edit Full address to change its ZIP.');
  if(nextCity.includes(','))throw Error('Enter a city without commas.');
  return [parsed.street,nextCity,[nextState,parsed.zip].filter(Boolean).join(' ')].filter(Boolean).join(', ')||null;
}
