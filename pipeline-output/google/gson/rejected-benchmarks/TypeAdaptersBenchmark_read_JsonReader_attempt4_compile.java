package com.google.gson.internal.bind;

import com.google.gson.internal.LazilyParsedNumber;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.Setup;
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

  private JsonReader jsonReader;

  private JsonReader jsonReaderBitSet;
  private JsonReader jsonReaderBoolean;
  private JsonReader jsonReaderByte;
  private JsonReader jsonReaderShort;
  private JsonReader jsonReaderInteger;
  private JsonReader jsonReaderAtomicInteger;
  private JsonReader jsonReaderAtomicLong;
  private JsonReader jsonReaderAtomicBoolean;
  private JsonReader jsonReaderAtomicIntegerArray;
  private JsonReader jsonReaderAtomicLongArray;
  private JsonReader jsonReaderLong;
  private JsonReader jsonReaderFloat;
  private JsonReader jsonReaderDouble;
  private JsonReader jsonReaderCharacter;
  private JsonReader jsonReaderString;
  private JsonReader jsonReaderBigDecimal;
  private JsonReader jsonReaderBigInteger;
  private JsonReader jsonReaderLazilyParsedNumber;
  private JsonReader jsonReaderStringBuilder;
  private JsonReader jsonReaderStringBuffer;
  private JsonReader jsonReaderURL;
  private JsonReader jsonReaderURI;
  private JsonReader jsonReaderInetAddress;
  private JsonReader jsonReaderUUID;
  private JsonReader jsonReaderCurrency;
  private JsonReader jsonReaderCalendar;
  private JsonReader jsonReaderLocale;

  @Setup
  public void setup() {
    jsonReaderBitSet = new JsonReader(new StringReader("[1,0,1,1,0,0,1]"));
    jsonReaderBoolean = new JsonReader(new StringReader("true"));
    jsonReaderByte = new JsonReader(new StringReader("127"));
    jsonReaderShort = new JsonReader(new StringReader("32767"));
    jsonReaderInteger = new JsonReader(new StringReader("2147483647"));
    jsonReaderAtomicInteger = new JsonReader(new StringReader("12345"));
    jsonReaderAtomicLong = new JsonReader(new StringReader("1234567890123"));
    jsonReaderAtomicBoolean = new JsonReader(new StringReader("true"));
    jsonReaderAtomicIntegerArray = new JsonReader(new StringReader("[1,2,3,4,5]"));
    jsonReaderAtomicLongArray = new JsonReader(new StringReader("[1234567890,9876543210]"));
    jsonReaderLong = new JsonReader(new StringReader("9223372036854775807"));
    jsonReaderFloat = new JsonReader(new StringReader("3.14"));
    jsonReaderDouble = new JsonReader(new StringReader("3.141592653589793"));
    jsonReaderCharacter = new JsonReader(new StringReader("\"a\""));
    jsonReaderString = new JsonReader(new StringReader("\"Hello, World!\""));
    jsonReaderBigDecimal = new JsonReader(new StringReader("\"1234567890.123456789\""));
    jsonReaderBigInteger = new JsonReader(new StringReader("\"12345678901234567890\""));
    jsonReaderLazilyParsedNumber = new JsonReader(new StringReader("\"1234567890\""));
    jsonReaderStringBuilder = new JsonReader(new StringReader("\"StringBuilderContent\""));
    jsonReaderStringBuffer = new JsonReader(new StringReader("\"StringBufferContent\""));
    jsonReaderURL = new JsonReader(new StringReader("\"http://example.com\""));
    jsonReaderURI = new JsonReader(new StringReader("\"http://example.com/path\""));
    jsonReaderInetAddress = new JsonReader(new StringReader("\"127.0.0.1\""));
    jsonReaderUUID = new JsonReader(new StringReader("\"123e4567-e89b-12d3-a456-426614174000\""));
    jsonReaderCurrency = new JsonReader(new StringReader("\"USD\""));
    jsonReaderCalendar = new JsonReader(new StringReader("{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":12,\"minute\":30,\"second\":45}"));
    jsonReaderLocale = new JsonReader(new StringReader("\"en_US\""));
  }

  @Benchmark
  public BitSet readBitSet() throws IOException {
    jsonReaderBitSet.setLenient(true);
    BitSet result = TypeAdapters.BIT_SET.read(jsonReaderBitSet);
    jsonReaderBitSet.close();
    jsonReaderBitSet = new JsonReader(new StringReader("[1,0,1,1,0,0,1]"));
    return result;
  }

  @Benchmark
  public Boolean readBoolean() throws IOException {
    Boolean result = TypeAdapters.BOOLEAN.read(jsonReaderBoolean);
    jsonReaderBoolean.close();
    jsonReaderBoolean = new JsonReader(new StringReader("true"));
    return result;
  }

  @Benchmark
  public Number readByte() throws IOException {
    Number result = TypeAdapters.BYTE.read(jsonReaderByte);
    jsonReaderByte.close();
    jsonReaderByte = new JsonReader(new StringReader("127"));
    return result;
  }

  @Benchmark
  public Number readShort() throws IOException {
    Number result = TypeAdapters.SHORT.read(jsonReaderShort);
    jsonReaderShort.close();
    jsonReaderShort = new JsonReader(new StringReader("32767"));
    return result;
  }

  @Benchmark
  public Number readInteger() throws IOException {
    Number result = TypeAdapters.INTEGER.read(jsonReaderInteger);
    jsonReaderInteger.close();
    jsonReaderInteger = new JsonReader(new StringReader("2147483647"));
    return result;
  }

  @Benchmark
  public AtomicInteger readAtomicInteger() throws IOException {
    AtomicInteger result = TypeAdapters.ATOMIC_INTEGER.read(jsonReaderAtomicInteger);
    jsonReaderAtomicInteger.close();
    jsonReaderAtomicInteger = new JsonReader(new StringReader("12345"));
    return result;
  }

  @Benchmark
  public AtomicLong readAtomicLong() throws IOException {
    TypeAdapters.TypeAdapter<Number> longAdapter = TypeAdapters.LONG;
    AtomicLong result = TypeAdapters.atomicLongAdapter(longAdapter).read(jsonReaderAtomicLong);
    jsonReaderAtomicLong.close();
    jsonReaderAtomicLong = new JsonReader(new StringReader("1234567890123"));
    return result;
  }

  @Benchmark
  public AtomicBoolean readAtomicBoolean() throws IOException {
    AtomicBoolean result = TypeAdapters.ATOMIC_BOOLEAN.read(jsonReaderAtomicBoolean);
    jsonReaderAtomicBoolean.close();
    jsonReaderAtomicBoolean = new JsonReader(new StringReader("true"));
    return result;
  }

  @Benchmark
  public AtomicIntegerArray readAtomicIntegerArray() throws IOException {
    AtomicIntegerArray result = TypeAdapters.ATOMIC_INTEGER_ARRAY.read(jsonReaderAtomicIntegerArray);
    jsonReaderAtomicIntegerArray.close();
    jsonReaderAtomicIntegerArray = new JsonReader(new StringReader("[1,2,3,4,5]"));
    return result;
  }

  @Benchmark
  public AtomicLongArray readAtomicLongArray() throws IOException {
    TypeAdapters.TypeAdapter<Number> longAdapter = TypeAdapters.LONG;
    AtomicLongArray result = TypeAdapters.atomicLongArrayAdapter(longAdapter).read(jsonReaderAtomicLongArray);
    jsonReaderAtomicLongArray.close();
    jsonReaderAtomicLongArray = new JsonReader(new StringReader("[1234567890,9876543210]"));
    return result;
  }

  @Benchmark
  public Number readLong() throws IOException {
    Number result = TypeAdapters.LONG.read(jsonReaderLong);
    jsonReaderLong.close();
    jsonReaderLong = new JsonReader(new StringReader("9223372036854775807"));
    return result;
  }

  @Benchmark
  public Number readFloat() throws IOException {
    Number result = TypeAdapters.FLOAT.read(jsonReaderFloat);
    jsonReaderFloat.close();
    jsonReaderFloat = new JsonReader(new StringReader("3.14"));
    return result;
  }

  @Benchmark
  public Number readDouble() throws IOException {
    Number result = TypeAdapters.DOUBLE.read(jsonReaderDouble);
    jsonReaderDouble.close();
    jsonReaderDouble = new JsonReader(new StringReader("3.141592653589793"));
    return result;
  }

  @Benchmark
  public Character readCharacter() throws IOException {
    Character result = TypeAdapters.CHARACTER.read(jsonReaderCharacter);
    jsonReaderCharacter.close();
    jsonReaderCharacter = new JsonReader(new StringReader("\"a\""));
    return result;
  }

  @Benchmark
  public String readString() throws IOException {
    String result = TypeAdapters.STRING.read(jsonReaderString);
    jsonReaderString.close();
    jsonReaderString = new JsonReader(new StringReader("\"Hello, World!\""));
    return result;
  }

  @Benchmark
  public BigDecimal readBigDecimal() throws IOException {
    BigDecimal result = TypeAdapters.BIG_DECIMAL.read(jsonReaderBigDecimal);
    jsonReaderBigDecimal.close();
    jsonReaderBigDecimal = new JsonReader(new StringReader("\"1234567890.123456789\""));
    return result;
  }

  @Benchmark
  public BigInteger readBigInteger() throws IOException {
    BigInteger result = TypeAdapters.BIG_INTEGER.read(jsonReaderBigInteger);
    jsonReaderBigInteger.close();
    jsonReaderBigInteger = new JsonReader(new StringReader("\"12345678901234567890\""));
    return result;
  }

  @Benchmark
  public LazilyParsedNumber readLazilyParsedNumber() throws IOException {
    LazilyParsedNumber result = TypeAdapters.LAZILY_PARSED_NUMBER.read(jsonReaderLazilyParsedNumber);
    jsonReaderLazilyParsedNumber.close();
    jsonReaderLazilyParsedNumber = new JsonReader(new StringReader("\"1234567890\""));
    return result;
  }

  @Benchmark
  public StringBuilder readStringBuilder() throws IOException {
    StringBuilder result = TypeAdapters.STRING_BUILDER.read(jsonReaderStringBuilder);
    jsonReaderStringBuilder.close();
    jsonReaderStringBuilder = new JsonReader(new StringReader("\"StringBuilderContent\""));
    return result;
  }

  @Benchmark
  public StringBuffer readStringBuffer() throws IOException {
    StringBuffer result = TypeAdapters.STRING_BUFFER.read(jsonReaderStringBuffer);
    jsonReaderStringBuffer.close();
    jsonReaderStringBuffer = new JsonReader(new StringReader("\"StringBufferContent\""));
    return result;
  }

  @Benchmark
  public URL readURL() throws IOException {
    URL result = TypeAdapters.URL.read(jsonReaderURL);
    jsonReaderURL.close();
    jsonReaderURL = new JsonReader(new StringReader("\"http://example.com\""));
    return result;
  }

  @Benchmark
  public URI readURI() throws IOException {
    URI result = TypeAdapters.URI.read(jsonReaderURI);
    jsonReaderURI.close();
    jsonReaderURI = new JsonReader(new StringReader("\"http://example.com/path\""));
    return result;
  }

  @Benchmark
  public InetAddress readInetAddress() throws IOException {
    InetAddress result = TypeAdapters.INET_ADDRESS.read(jsonReaderInetAddress);
    jsonReaderInetAddress.close();
    jsonReaderInetAddress = new JsonReader(new StringReader("\"127.0.0.1\""));
    return result;
  }

  @Benchmark
  public UUID readUUID() throws IOException {
    UUID result = TypeAdapters.UUID.read(jsonReaderUUID);
    jsonReaderUUID.close();
    jsonReaderUUID = new JsonReader(new StringReader("\"123e4567-e89b-12d3-a456-426614174000\""));
    return result;
  }

  @Benchmark
  public Currency readCurrency() throws IOException {
    Currency result = TypeAdapters.CURRENCY.read(jsonReaderCurrency);
    jsonReaderCurrency.close();
    jsonReaderCurrency = new JsonReader(new StringReader("\"USD\""));
    return result;
  }

  @Benchmark
  public Calendar readCalendar() throws IOException {
    Calendar result = TypeAdapters.CALENDAR.read(jsonReaderCalendar);
    jsonReaderCalendar.close();
    jsonReaderCalendar = new JsonReader(new StringReader("{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":12,\"minute\":30,\"second\":45}"));
    return result;
  }

  @Benchmark
  public Locale readLocale() throws IOException {
    Locale result = TypeAdapters.LOCALE.read(jsonReaderLocale);
    jsonReaderLocale.close();
    jsonReaderLocale = new JsonReader(new StringReader("\"en_US\""));
    return result;
  }
}
