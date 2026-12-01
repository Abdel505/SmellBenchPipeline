package com.google.gson.internal.bind;

import com.google.gson.stream.JsonReader;
import org.openjdk.jmh.annotations.*;
import java.io.IOException;
import java.io.StringReader;
import java.util.BitSet;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;
import org.openjdk.jmh.annotations.Setup;

@BenchmarkMode(Mode.Throughput)
@OutputTimeUnit(TimeUnit.MILLISECONDS)
@State(Scope.Thread)
public class TypeAdaptersBenchmark_read_JsonReader {

  private JsonReader jsonReader;

  private String jsonBitSet;
  private String jsonBoolean;
  private String jsonByte;
  private String jsonShort;
  private String jsonInteger;
  private String jsonAtomicInteger;
  private String jsonAtomicBoolean;
  private String jsonAtomicIntegerArray;
  private String jsonLong;
  private String jsonFloat;
  private String jsonDouble;
  private String jsonCharacter;
  private String jsonString;
  private String jsonBigDecimal;
  private String jsonBigInteger;
  private String jsonLazilyParsedNumber;
  private String jsonStringBuilder;
  private String jsonStringBuffer;
  private String jsonURL;
  private String jsonURI;
  private String jsonInetAddress;
  private String jsonUUID;
  private String jsonCurrency;
  private String jsonCalendar;
  private String jsonLocale;

  @Setup(Level.Invocation)
  public void setup() {
    jsonBitSet = "[1,0,1,0,1]";
    jsonBoolean = "true";
    jsonByte = "127";
    jsonShort = "32767";
    jsonInteger = "2147483647";
    jsonAtomicInteger = "12345";
    jsonAtomicBoolean = "true";
    jsonAtomicIntegerArray = "[1,2,3,4,5]";
    jsonLong = "9223372036854775807";
    jsonFloat = "3.14";
    jsonDouble = "3.141592653589793";
    jsonCharacter = "\"a\"";
    jsonString = "\"hello world\"";
    jsonBigDecimal = "\"12345.6789\"";
    jsonBigInteger = "\"12345678901234567890\"";
    jsonLazilyParsedNumber = "\"1234567890\"";
    jsonStringBuilder = "\"string builder\"";
    jsonStringBuffer = "\"string buffer\"";
    jsonURL = "\"http://example.com\"";
    jsonURI = "\"http://example.com\"";
    jsonInetAddress = "\"127.0.0.1\"";
    jsonUUID = "\"123e4567-e89b-12d3-a456-426614174000\"";
    jsonCurrency = "\"USD\"";
    jsonCalendar = "{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":10,\"minute\":30,\"second\":45}";
    jsonLocale = "\"en_US\"";
  }

  private JsonReader reader(String json) {
    return new JsonReader(new StringReader(json));
  }

  @Benchmark
  public BitSet readBitSet() throws IOException {
    jsonReader = reader(jsonBitSet);
    return TypeAdapters.BIT_SET.read(jsonReader);
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    jsonReader = reader(jsonBoolean);
    return TypeAdapters.BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public Number readByte() throws IOException {
    jsonReader = reader(jsonByte);
    return TypeAdapters.BYTE.read(jsonReader);
  }

  @Benchmark
  public Number readShort() throws IOException {
    jsonReader = reader(jsonShort);
    return TypeAdapters.SHORT.read(jsonReader);
  }

  @Benchmark
  public Number readInteger() throws IOException {
    jsonReader = reader(jsonInteger);
    return TypeAdapters.INTEGER.read(jsonReader);
  }

  @Benchmark
  public java.util.concurrent.atomic.AtomicInteger readAtomicInteger() throws IOException {
    jsonReader = reader(jsonAtomicInteger);
    return TypeAdapters.ATOMIC_INTEGER.read(jsonReader);
  }

  @Benchmark
  public java.util.concurrent.atomic.AtomicBoolean readAtomicBoolean() throws IOException {
    jsonReader = reader(jsonAtomicBoolean);
    return TypeAdapters.ATOMIC_BOOLEAN.read(jsonReader);
  }

  @Benchmark
  public java.util.concurrent.atomic.AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    jsonReader = reader(jsonAtomicIntegerArray);
    return TypeAdapters.ATOMIC_INTEGER_ARRAY.read(jsonReader);
  }

  @Benchmark
  public Number readLong() throws IOException {
    jsonReader = reader(jsonLong);
    return TypeAdapters.LONG.read(jsonReader);
  }

  @Benchmark
  public Number readFloat() throws IOException {
    jsonReader = reader(jsonFloat);
    return TypeAdapters.FLOAT.read(jsonReader);
  }

  @Benchmark
  public Number readDouble() throws IOException {
    jsonReader = reader(jsonDouble);
    return TypeAdapters.DOUBLE.read(jsonReader);
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    jsonReader = reader(jsonCharacter);
    return TypeAdapters.CHARACTER.read(jsonReader);
  }

  @Benchmark
  public String readString() throws IOException {
    jsonReader = reader(jsonString);
    return TypeAdapters.STRING.read(jsonReader);
  }

  @Benchmark
  public java.math.BigDecimal readBigDecimal() throws IOException {
    jsonReader = reader(jsonBigDecimal);
    return TypeAdapters.BIG_DECIMAL.read(jsonReader);
  }

  @Benchmark
  public java.math.BigInteger readBigInteger() throws IOException {
    jsonReader = reader(jsonBigInteger);
    return TypeAdapters.BIG_INTEGER.read(jsonReader);
  }

  @Benchmark
  public com.google.gson.internal.LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    jsonReader = reader(jsonLazilyParsedNumber);
    return TypeAdapters.LAZILY_PARSED_NUMBER.read(jsonReader);
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    jsonReader = reader(jsonStringBuilder);
    return TypeAdapters.STRING_BUILDER.read(jsonReader);
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    jsonReader = reader(jsonStringBuffer);
    return TypeAdapters.STRING_BUFFER.read(jsonReader);
  }

  @Benchmark
  public java.net.URL readURL() throws IOException {
    jsonReader = reader(jsonURL);
    return TypeAdapters.URL.read(jsonReader);
  }

  @Benchmark
  public java.net.URI readURI() throws IOException {
    jsonReader = reader(jsonURI);
    return TypeAdapters.URI.read(jsonReader);
  }

  @Benchmark
  public java.net.InetAddress readInetAddress() throws IOException {
    jsonReader = reader(jsonInetAddress);
    return TypeAdapters.INET_ADDRESS.read(jsonReader);
  }

  @Benchmark
  public java.util.UUID readUUID() throws IOException {
    jsonReader = reader(jsonUUID);
    return TypeAdapters.UUID.read(jsonReader);
  }

  @Benchmark
  public java.util.Currency readCurrency() throws IOException {
    jsonReader = reader(jsonCurrency);
    return TypeAdapters.CURRENCY.read(jsonReader);
  }

  @Benchmark
  public java.util.Calendar readCalendar() throws IOException {
    jsonReader = reader(jsonCalendar);
    return TypeAdapters.CALENDAR.read(jsonReader);
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    jsonReader = reader(jsonLocale);
    return TypeAdapters.LOCALE.read(jsonReader);
  }
}
