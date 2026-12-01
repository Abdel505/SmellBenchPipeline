package com.google.gson.internal.bind;

import com.google.gson.internal.LazilyParsedNumber;
import com.google.gson.stream.JsonReader;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;

import java.io.IOException;
import java.io.StringReader;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.net.InetAddress;
import java.net.URI;
import java.net.URL;
import java.util.BitSet;
import java.util.Calendar;
import java.util.Currency;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicIntegerArray;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicLongArray;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;

@State(Scope.Thread)
public class TypeAdaptersBenchmark_read_JsonReader {

  private JsonReader jsonReader(String json) {
    return new JsonReader(new StringReader(json));
  }

  @Benchmark
  public BitSet readBitSet() throws IOException {
    JsonReader in = jsonReader("[1,0,1,1,0]");
    return TypeAdapters.BIT_SET.read(in);
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    JsonReader in = jsonReader("true");
    return TypeAdapters.BOOLEAN.read(in);
  }

  @Benchmark
  public Number readByte() throws IOException {
    JsonReader in = jsonReader("123");
    return TypeAdapters.BYTE.read(in);
  }

  @Benchmark
  public Number readShort() throws IOException {
    JsonReader in = jsonReader("12345");
    return TypeAdapters.SHORT.read(in);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    JsonReader in = jsonReader("123456");
    return TypeAdapters.INTEGER.read(in);
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    JsonReader in = jsonReader("123456");
    return TypeAdapters.ATOMIC_INTEGER.read(in);
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    JsonReader in = jsonReader("123456789");
    return TypeAdapters.atomicLongAdapter(TypeAdapters.LONG).read(in);
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    JsonReader in = jsonReader("true");
    return TypeAdapters.ATOMIC_BOOLEAN.read(in);
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    JsonReader in = jsonReader("[1,2,3,4]");
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(in);
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    JsonReader in = jsonReader("[1,2,3,4]");
    return TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).read(in);
  }

  @Benchmark
  public Number readLong() throws IOException {
    JsonReader in = jsonReader("123456789");
    return TypeAdapters.LONG.read(in);
  }

  @Benchmark
  public Number readLongAsString() throws IOException {
    JsonReader in = jsonReader("\"123456789\"");
    return TypeAdapters.LONG_AS_STRING.read(in);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    JsonReader in = jsonReader("123.456");
    return TypeAdapters.FLOAT.read(in);
  }

  @Benchmark
  public Number readFloatStrict() throws IOException {
    JsonReader in = jsonReader("123.456");
    return TypeAdapters.FLOAT_STRICT.read(in);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    JsonReader in = jsonReader("123.456789");
    return TypeAdapters.DOUBLE.read(in);
  }

  @Benchmark
  public Number readDoubleStrict() throws IOException {
    JsonReader in = jsonReader("123.456789");
    return TypeAdapters.DOUBLE_STRICT.read(in);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    JsonReader in = jsonReader("\"a\"");
    return TypeAdapters.CHARACTER.read(in);
  }

  @Benchmark
  public String readString() throws IOException {
    JsonReader in = jsonReader("\"hello\"");
    return TypeAdapters.STRING.read(in);
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    JsonReader in = jsonReader("\"12345.6789\"");
    return TypeAdapters.BIG_DECIMAL.read(in);
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    JsonReader in = jsonReader("\"12345678901234567890\"");
    return TypeAdapters.BIG_INTEGER.read(in);
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    JsonReader in = jsonReader("\"1234567890.12345\"");
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(in);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    JsonReader in = jsonReader("\"string builder\"");
    return TypeAdapters.STRING_BUILDER.read(in);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    JsonReader in = jsonReader("\"string buffer\"");
    return TypeAdapters.STRING_BUFFER.read(in);
  }

  @Benchmark
  public URL readURL() throws IOException {
    JsonReader in = jsonReader("\"http://example.com\"");
    return TypeAdapters.URL.read(in);
  }

  @Benchmark
  public URI readURI() throws IOException {
    JsonReader in = jsonReader("\"http://example.com/path\"");
    return TypeAdapters.URI.read(in);
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    JsonReader in = jsonReader("\"127.0.0.1\"");
    return TypeAdapters.INET_ADDRESS.read(in);
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    JsonReader in = jsonReader("\"123e4567-e89b-12d3-a456-426614174000\"");
    return TypeAdapters.UUID.read(in);
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    JsonReader in = jsonReader("\"USD\"");
    return TypeAdapters.CURRENCY.read(in);
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    JsonReader in = jsonReader("{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}");
    return TypeAdapters.CALENDAR.read(in);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    JsonReader in = jsonReader("\"en_US\"");
    return TypeAdapters.LOCALE.read(in);
  }
}
