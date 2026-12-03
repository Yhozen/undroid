import android.media.*;
/** GbBench W H N [usage]: per-frame cost of the decoder-style gralloc round trip on a YV12 buffer:
 *  dequeue+CPU-write lock (writer), unlock+queue, acquire+CPU-read lock (reader). */
public class GbBench {
  public static void main(String[] a) throws Exception {
    int w=Integer.parseInt(a[0]), h=Integer.parseInt(a[1]), n=Integer.parseInt(a[2]);
    long usage = a.length>3 ? Long.decode(a[3]) : 0x3L; // CPU_READ_OFTEN
    int YV12=0x32315659;
    ImageReader r=ImageReader.newInstance(w,h,YV12,3,usage);
    ImageWriter wr=ImageWriter.newInstance(r.getSurface(),3,YV12);
    long tDeq=0,tW=0,tQ=0,tAcq=0,tR=0,tC=0; int done=0;
    for (int i=0;i<n+3;i++) {
      long t0=System.nanoTime();
      Image in=wr.dequeueInputImage(); long t1=System.nanoTime();
      Image.Plane[] p=in.getPlanes(); java.nio.ByteBuffer y=p[0].getBuffer(); for (int k=0;k<y.capacity();k+=4096) y.put(k,(byte)i); long t2=System.nanoTime();
      wr.queueInputImage(in); long t3=System.nanoTime();
      Image out=null; while(out==null){ out=r.acquireNextImage(); if(out==null) Thread.sleep(1);} long t4=System.nanoTime();
      Image.Plane[] q=out.getPlanes(); int s=q[0].getBuffer().get(0)+q[1].getBuffer().get(0); long t5=System.nanoTime();
      out.close(); long t6=System.nanoTime();
      if (i>=3) { tDeq+=t1-t0; tW+=t2-t1; tQ+=t3-t2; tAcq+=t4-t3; tR+=t5-t4; tC+=t6-t5; done++; }
    }
    double d=done*1e6;
    System.out.println(String.format("%dx%d usage=0x%x n=%d per-frame ms: dequeue=%.1f writeLock+touch=%.1f queue(unlock)=%.1f acquire=%.1f readLock=%.1f close=%.1f total=%.1f",
      w,h,usage,done,tDeq/d,tW/d,tQ/d,tAcq/d,tR/d,tC/d,(tDeq+tW+tQ+tAcq+tR+tC)/d));
    wr.close(); r.close();
  }
}
