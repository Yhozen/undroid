import java.lang.reflect.*;
import java.nio.ByteBuffer;
/** Bench FILE [maxFrames] [codecName]: decode FILE's video track to ByteBuffers (no surface) and report decode fps. */
public class Bench {
  static java.util.HashMap<String,Method> cache=new java.util.HashMap<>();
  static Object call(Object o, String m, Object... a) throws Exception {
    String k=o.getClass().getName()+"#"+m+"/"+a.length; Method c=cache.get(k);
    if (c!=null) return c.invoke(o,a);
    for (Method x : o.getClass().getMethods()) if (x.getName().equals(m) && x.getParameterCount()==a.length) { try { Object r=x.invoke(o,a); cache.put(k,x); return r;} catch (IllegalArgumentException e) {} }
    throw new NoSuchMethodException(m);
  }
  public static void main(String[] args) throws Exception {
    String path=args[0]; int max=args.length>1?Integer.parseInt(args[1]):1000;
    Class<?> E=Class.forName("android.media.MediaExtractor");
    Object ex=E.getConstructor().newInstance(); call(ex,"setDataSource",path);
    int n=(Integer)call(ex,"getTrackCount"); int vt=-1; Object fmt=null;
    for (int i=0;i<n;i++){ Object f=call(ex,"getTrackFormat",i); if(((String)call(f,"getString","mime")).startsWith("video/")){vt=i;fmt=f;} }
    call(ex,"selectTrack",vt);
    Class<?> C=Class.forName("android.media.MediaCodec");
    String mime=(String)call(fmt,"getString","mime");
    Object codec= args.length>2 ? C.getMethod("createByCodecName",String.class).invoke(null,args[2]) : C.getMethod("createDecoderByType",String.class).invoke(null,mime);
    Method conf=null; for(Method m:C.getMethods()) if(m.getName().equals("configure")&&m.getParameterCount()==4&&m.getParameterTypes()[1].getName().equals("android.view.Surface")) conf=m;
    conf.invoke(codec,fmt,null,null,0); call(codec,"start");
    Class<?> BI=Class.forName("android.media.MediaCodec$BufferInfo"); Object info=BI.getConstructor().newInstance();
    int out=0; boolean eos=false; long t0=System.nanoTime(), tFirst=0, tLast=0;
    while (out<max && System.nanoTime()-t0<120_000_000_000L) {
      if(!eos){ int ii=(Integer)call(codec,"dequeueInputBuffer",5000L);
        if(ii>=0){ ByteBuffer b=(ByteBuffer)call(codec,"getInputBuffer",ii); int sz=(Integer)call(ex,"readSampleData",b,0);
          if(sz<0){ call(codec,"queueInputBuffer",ii,0,0,0L,4); eos=true;} else { call(codec,"queueInputBuffer",ii,0,sz,(Long)call(ex,"getSampleTime"),0); call(ex,"advance"); } } }
      int oi=(Integer)call(codec,"dequeueOutputBuffer",info,5000L);
      if(oi>=0){ boolean end=(BI.getField("flags").getInt(info)&4)!=0; int size=BI.getField("size").getInt(info);
        call(codec,"releaseOutputBuffer",oi,false); if(end) break; if(size>0){ out++; tLast=System.nanoTime(); if(out==1) tFirst=tLast; } }
    }
    double steady = out>1 ? (out-1)/((tLast-tFirst)/1e9) : 0;
    System.out.println(String.format("%s %s frames=%d first=%dms steady_fps=%.2f total=%dms", call(codec,"getName"), mime, out, (tFirst-t0)/1000000, steady, (tLast-t0)/1000000));
    call(codec,"stop"); call(codec,"release");
  }
}
