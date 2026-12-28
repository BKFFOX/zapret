using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.NetworkInformation;
using System.Net.WebSockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ZapretMetrics {
 public sealed class Result {
  public string Name {get;set;}
  public bool OK {get;set;}
  public long Ms {get;set;}
  public string Status {get;set;}
  public string Protocol {get;set;}
  public string Host {get;set;}
  public string Address {get;set;}
  public int Sent {get;set;}
  public int Received {get;set;}
  public double? PingMs {get;set;}
  public double? Loss {get;set;}
  public double? Jitter {get;set;}
  public long? MinMs {get;set;}
  public long? MaxMs {get;set;}
  public string Samples {get;set;}
  public string IcmpStatus {get;set;}
  public string WebCode {get;set;}
  public void Summarize(long[] samples){
   Sent=samples.Length;
   long[] good=samples.Where(x=>x>=0).ToArray();
   Received=good.Length;
   MinMs=MaxMs=null; PingMs=Jitter=Loss=null;
   if(Sent>0) Loss=Math.Round(100.0*(Sent-Received)/Sent,2);
   if(Received>0){
    MinMs=good.Min(); MaxMs=good.Max();
    PingMs=Math.Round(good.Average(),2);
   }
   long sum=0; int pairs=0;
   for(int i=1;i<Sent;i++){
    if(samples[i]<0 || samples[i-1]<0) continue;
    sum+=Math.Abs(samples[i]-samples[i-1]); pairs++;
   }
   if(pairs>0) Jitter=Math.Round((double)sum/pairs,2);
   Samples=String.Join(" ",samples.Select(x=>x<0?"—":x.ToString()).ToArray());
  }
 }
 public sealed class Check : IDisposable {
  readonly CancellationTokenSource stop=new CancellationTokenSource();
  public volatile string Phase="Подготовка";
  public int Count;
  public int Completed;
  public void Cancel(){stop.Cancel();}
  public void Dispose(){stop.Dispose();}
  static readonly byte[] Payload=Encoding.ASCII.GetBytes("abcdefghijklmnopqrstuvwabcdefghi");
  public static int PacketSize {get{return Payload.Length;}}
  async Task Echo(Result r,int count){
   var ct=stop.Token;
   var samples=new List<long>();
   r.IcmpStatus="DNS";
   try{
    var dns=Dns.GetHostAddressesAsync(r.Host);
    if(await Task.WhenAny(dns,Task.Delay(count==1?2000:5000,ct)).ConfigureAwait(false)!=dns){r.IcmpStatus="DNS • тайм-аут";return;}
    IPAddress ip=(await dns.ConfigureAwait(false)).FirstOrDefault();
    if(ip==null)return;
    r.Address=ip.ToString();
    r.IcmpStatus="OK";
    using(var ping=new Ping()){
     for(int i=0;i<count;i++){
      ct.ThrowIfCancellationRequested();
      var clock=Stopwatch.StartNew();
      Task<PingReply> send=ping.SendPingAsync(ip,count==1?1500:4000,Payload);
      var reply=await send.ConfigureAwait(false);
      if(reply.Status==IPStatus.Success){samples.Add(reply.RoundtripTime);}
      else{
       samples.Add(-1);
       r.IcmpStatus=reply.Status==IPStatus.TimedOut?"Нет ответа":reply.Status.ToString();
      }
      Interlocked.Increment(ref Completed);
      int wait=1000-(int)clock.ElapsedMilliseconds;
      if(i+1<count && wait>0)await Task.Delay(wait,ct).ConfigureAwait(false);
     }
    }
   }catch(OperationCanceledException){throw;}
   catch(Exception ex){r.IcmpStatus=(r.Address==null?"DNS • ":"ICMP • ")+ex.GetBaseException().Message;}
   finally{
    r.Summarize(samples.ToArray());
    if(samples.Count<count){
     r.Loss=null;
     Interlocked.Add(ref Completed,count-samples.Count);
    }else if(r.Received>0 && r.Received<count)r.IcmpStatus="Часть пакетов без ответа";
   }
  }
  static bool Valid(string pattern,byte[] b,Uri final){
   switch(pattern){
    case "SITE":return b.Length>0 && final.Scheme=="https";
    case "PNG":return b.Length>100 && b[0]==137 && b[1]==80 && b[2]==78 && b[3]==71;
    case "JPEG":return b.Length>100 && b[0]==255 && b[1]==216;
    default:return Regex.IsMatch(Encoding.UTF8.GetString(b),pattern,RegexOptions.IgnoreCase,TimeSpan.FromSeconds(1));
   }
  }
  async Task Web(Result r,Uri uri,string pattern,int timeout){
   using(var handler=new HttpClientHandler{UseProxy=false,AllowAutoRedirect=pattern=="SITE",MaxAutomaticRedirections=4})
   using(var client=new HttpClient(handler)){
    client.Timeout=TimeSpan.FromMilliseconds(timeout);
    client.MaxResponseContentBufferSize=8388608;
    client.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64) Zapret/4.0");
    var sw=Stopwatch.StartNew();
    try{
     using(var resp=await client.GetAsync(uri,HttpCompletionOption.ResponseContentRead,stop.Token).ConfigureAwait(false)){
      sw.Stop();
      r.WebCode=((int)resp.StatusCode).ToString();
      r.Status="HTTP "+r.WebCode;
      if(resp.StatusCode==HttpStatusCode.OK){
       byte[] body=await resp.Content.ReadAsByteArrayAsync().ConfigureAwait(false);
       r.OK=Valid(pattern,body,resp.RequestMessage.RequestUri);
       r.Status=r.OK?"OK":"неожиданный ответ";
      }
     }
    }catch(OperationCanceledException){r.Status="тайм-аут";}
    catch(Exception e){r.Status="сбой сети";r.WebCode=e.GetBaseException().Message;}
    finally{sw.Stop(); r.Ms=sw.ElapsedMilliseconds;}
   }
  }
  async Task Socket(Result r,Uri uri){
   using(var deadline=CancellationTokenSource.CreateLinkedTokenSource(stop.Token))
   using(var ws=new ClientWebSocket()){
    deadline.CancelAfter(4500);
    byte[] b=new byte[16384];
    int n=0;
    var sw=Stopwatch.StartNew();
    try{
     await ws.ConnectAsync(uri,deadline.Token).ConfigureAwait(false);
     while(n<b.Length){
      var v=await ws.ReceiveAsync(new ArraySegment<byte>(b,n,b.Length-n),deadline.Token).ConfigureAwait(false);
      n+=v.Count;
      if(v.EndOfMessage || v.MessageType==WebSocketMessageType.Close)break;
     }
     sw.Stop();
     r.OK=Regex.IsMatch(Encoding.UTF8.GetString(b,0,n),@"""op""\s*:\s*10\b");
     r.Status=r.OK?"OK":"Нет приветствия";
    }catch(OperationCanceledException){r.Status="тайм-аут";}
    catch(Exception e){r.Status="сбой сети";r.WebCode=e.GetBaseException().Message;}
    finally{sw.Stop(); r.Ms=sw.ElapsedMilliseconds;}
   }
  }
  public async Task<Result[]> Run(string[] targets,int echoes,int timeout){
   if(echoes<0 || echoes>20)throw new ArgumentOutOfRangeException("echoes");
   var parts=targets.Select(t=>t.Split(new[]{'|'},3)).ToArray();
   var urls=parts.Select(p=>new Uri(p[1])).ToArray();
   var rows=parts.Select((p,i)=>new Result{Name=p[0],Host=urls[i].IdnHost,Protocol=urls[i].Scheme=="wss"?"WSS":"HTTPS"}).ToArray();
   Count=rows.Length*echoes;
   // Single echo per host for profile comparisons. Do not delay a trial on filtered ICMP.
   Task single=Task.FromResult(0);
   if(echoes==1)single=Task.WhenAll(rows.Select(r=>Task.Run(()=>Echo(r,1))));
   if(echoes>1){
    Phase="ICMP";
    await Task.WhenAll(rows.Select(r=>Task.Run(()=>Echo(r,echoes)))).ConfigureAwait(false);
   }
   stop.Token.ThrowIfCancellationRequested();
   Phase="HTTPS и WSS";
   await Task.WhenAll(rows.Select((r,i)=>Task.Run(()=>r.Protocol=="WSS"?Socket(r,urls[i]):Web(r,urls[i],parts[i][2],timeout)))).ConfigureAwait(false);
   stop.Token.ThrowIfCancellationRequested();
   await single.ConfigureAwait(false);
   Phase="Готово";
   return rows;
  }
 }
}
