package com.google.gson.internal.bind;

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

  private JsonReader classReader;
  private JsonReader bitSetReader;
  private JsonReader booleanReader;
  private JsonReader booleanAsStringReader;
  private JsonReader byteReader;
  private JsonReader shortReader;
  private JsonReader integerReader;
  private JsonReader atomicIntegerReader;
  private JsonReader atomicLongReader;
  private JsonReader atomicBooleanReader;
  private JsonReader atomicIntegerArrayReader;
  private JsonReader atomicLongArrayReader;
  private JsonReader longReader;
  private JsonReader longAsStringReader;
  private JsonReader floatReader;
  private JsonReader floatStrictReader;
  private JsonReader doubleReader;
  private JsonReader doubleStrictReader;
  private JsonReader characterReader;
  private JsonReader stringReader;
  private JsonReader bigDecimalReader;
  private JsonReader bigIntegerReader;
  private JsonReader lazilyParsedNumberReader;
  private JsonReader stringBuilderReader;
  private JsonReader stringBufferReader;
  private JsonReader urlReader;
  private JsonReader uriReader;
  private JsonReader inetAddressReader;
  private JsonReader uuidReader;
  private JsonReader currencyReader;
  private JsonReader calendarReader;
  private JsonReader localeReader;

  private final TypeAdapters.TypeAdapter<Class> classAdapter = TypeAdapters.CLASS;
  private final TypeAdapters.TypeAdapter<BitSet> bitSetAdapter = TypeAdapters.BIT_SET;
  private final TypeAdapters.TypeAdapter<Boolean> booleanAdapter = TypeAdapters.BOOLEAN;
  private final TypeAdapters.TypeAdapter<Boolean> booleanAsStringAdapter = TypeAdapters.BOOLEAN_AS_STRING;
  private final TypeAdapters.TypeAdapter<Number> byteAdapter = TypeAdapters.BYTE;
  private final TypeAdapters.TypeAdapter<Number> shortAdapter = TypeAdapters.SHORT;
  private final TypeAdapters.TypeAdapter<Number> integerAdapter = TypeAdapters.INTEGER;
  private final TypeAdapters.TypeAdapter<AtomicInteger> atomicIntegerAdapter = TypeAdapters.ATOMIC_INTEGER;
  private final TypeAdapters.TypeAdapter<AtomicLong> atomicLongAdapter = TypeAdapters.atomicLongAdapter(TypeAdapters.LONG);
  private final TypeAdapters.TypeAdapter<AtomicBoolean> atomicBooleanAdapter = TypeAdapters.ATOMIC_BOOLEAN;
  private final TypeAdapters.TypeAdapter<AtomicIntegerArray> atomicIntegerArrayAdapter = TypeAdapters.ATOMIC_INTEGER_ARRAY;
  private final TypeAdapters.TypeAdapter<AtomicLongArray> atomicLongArrayAdapter = TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG);
  private final TypeAdapters.TypeAdapter<Number> longAdapter = TypeAdapters.LONG;
  private final TypeAdapters.TypeAdapter<Number> longAsStringAdapter = TypeAdapters.LONG_AS_STRING;
  private final TypeAdapters.TypeAdapter<Number> floatAdapter = TypeAdapters.FLOAT;
  private final TypeAdapters.TypeAdapter<Number> floatStrictAdapter = TypeAdapters.FLOAT_STRICT;
  private final TypeAdapters.TypeAdapter<Number> doubleAdapter = TypeAdapters.DOUBLE;
  private final TypeAdapters.TypeAdapter<Number> doubleStrictAdapter = TypeAdapters.DOUBLE_STRICT;
  private final TypeAdapters.TypeAdapter<Character> characterAdapter = TypeAdapters.CHARACTER;
  private final TypeAdapters.TypeAdapter<String> stringAdapter = TypeAdapters.STRING;
  private final TypeAdapters.TypeAdapter<BigDecimal> bigDecimalAdapter = TypeAdapters.BIG_DECIMAL;
  private final TypeAdapters.TypeAdapter<BigInteger> bigIntegerAdapter = TypeAdapters.BIG_INTEGER;
  private final TypeAdapters.TypeAdapter<TypeAdapters.LazilyParsedNumber> lazilyParsedNumberAdapter = TypeAdapters.LAZILY_PARSED_NUMBER;
  private final TypeAdapters.TypeAdapter<StringBuilder> stringBuilderAdapter = TypeAdapters.STRING_BUILDER;
  private final TypeAdapters.TypeAdapter<StringBuffer> stringBufferAdapter = TypeAdapters.STRING_BUFFER;
  private final TypeAdapters.TypeAdapter<URL> urlAdapter = TypeAdapters.URL;
  private final TypeAdapters.TypeAdapter<URI> uriAdapter = TypeAdapters.URI;
  private final TypeAdapters.TypeAdapter<InetAddress> inetAddressAdapter = TypeAdapters.INET_ADDRESS;
  private final TypeAdapters.TypeAdapter<UUID> uuidAdapter = TypeAdapters.UUID;
  private final TypeAdapters.TypeAdapter<Currency> currencyAdapter = TypeAdapters.CURRENCY;
  private final TypeAdapters.TypeAdapter<Calendar> calendarAdapter = TypeAdapters.CALENDAR;
  private final TypeAdapters.TypeAdapter<Locale> localeAdapter = TypeAdapters.LOCALE;

  @Setup
  public void setup() throws Exception {
    classReader = new JsonReader(new StringReader("\"java.lang.String\""));
    bitSetReader = new JsonReader(new StringReader("[1,0,1,1,0]"));
    booleanReader = new JsonReader(new StringReader("true"));
    booleanAsStringReader = new JsonReader(new StringReader("\"true\""));
    byteReader = new JsonReader(new StringReader("123"));
    shortReader = new JsonReader(new StringReader("12345"));
    integerReader = new JsonReader(new StringReader("123456789"));
    atomicIntegerReader = new JsonReader(new StringReader("123456789"));
    atomicLongReader = new JsonReader(new StringReader("1234567890123"));
    atomicBooleanReader = new JsonReader(new StringReader("true"));
    atomicIntegerArrayReader = new JsonReader(new StringReader("[1,2,3,4,5]"));
    atomicLongArrayReader = new JsonReader(new StringReader("[1234567890123,1234567890124]"));
    longReader = new JsonReader(new StringReader("1234567890123"));
    longAsStringReader = new JsonReader(new StringReader("1234567890123"));
    floatReader = new JsonReader(new StringReader("123.456"));
    floatStrictReader = new JsonReader(new StringReader("123.456"));
    doubleReader = new JsonReader(new StringReader("123.4567890123"));
    doubleStrictReader = new JsonReader(new StringReader("123.4567890123"));
    characterReader = new JsonReader(new StringReader("\"a\""));
    stringReader = new JsonReader(new StringReader("\"hello world\""));
    bigDecimalReader = new JsonReader(new StringReader("\"1234567890.123456789\""));
    bigIntegerReader = new JsonReader(new StringReader("\"12345678901234567890\""));
    lazilyParsedNumberReader = new JsonReader(new StringReader("\"1234567890.123456789\""));
    stringBuilderReader = new JsonReader(new StringReader("\"string builder\""));
    stringBufferReader = new JsonReader(new StringReader("\"string buffer\""));
    urlReader = new JsonReader(new StringReader("\"http://example.com\""));
    uriReader = new JsonReader(new StringReader("\"http://example.com\""));
    inetAddressReader = new JsonReader(new StringReader("\"127.0.0.1\""));
    uuidReader = new JsonReader(new StringReader("\"123e4567-e89b-12d3-a456-426614174000\""));
    currencyReader = new JsonReader(new StringReader("\"USD\""));
    calendarReader = new JsonReader(new StringReader("{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":12,\"minute\":30,\"second\":45}"));
    localeReader = new JsonReader(new StringReader("\"en_US\""));
  }

  @Benchmark
  public Class<?> benchmarkClassRead() throws IOException {
    classReader.setLenient(true);
    classReader.beginArray(); // to force UnsupportedOperationException, but TypeAdapters.CLASS throws always
    try {
      return classAdapter.read(classReader);
    } catch (UnsupportedOperationException e) {
      return null;
    }
  }

  @Benchmark
  public BitSet benchmarkBitSetRead() throws IOException {
    bitSetReader.setLenient(true);
    BitSet result = bitSetAdapter.read(bitSetReader);
    bitSetReader = new JsonReader(new StringReader("[1,0,1,1,0]"));
    return result;
  }

  @Benchmark
  public Boolean benchmarkBooleanRead() throws IOException {
    booleanReader.setLenient(true);
    Boolean result = booleanAdapter.read(booleanReader);
    booleanReader = new JsonReader(new StringReader("true"));
    return result;
  }

  @Benchmark
  public Boolean benchmarkBooleanAsStringRead() throws IOException {
    booleanAsStringReader.setLenient(true);
    Boolean result = booleanAsStringAdapter.read(booleanAsStringReader);
    booleanAsStringReader = new JsonReader(new StringReader("\"true\""));
    return result;
  }

  @Benchmark
  public Number benchmarkByteRead() throws IOException {
    byteReader.setLenient(true);
    Number result = byteAdapter.read(byteReader);
    byteReader = new JsonReader(new StringReader("123"));
    return result;
  }

  @Benchmark
  public Number benchmarkShortRead() throws IOException {
    shortReader.setLenient(true);
    Number result = shortAdapter.read(shortReader);
    shortReader = new JsonReader(new StringReader("12345"));
    return result;
  }

  @Benchmark
  public Number benchmarkIntegerRead() throws IOException {
    integerReader.setLenient(true);
    Number result = integerAdapter.read(integerReader);
    integerReader = new JsonReader(new StringReader("123456789"));
    return result;
  }

  @Benchmark
  public AtomicInteger benchmarkAtomicIntegerRead() throws IOException {
    atomicIntegerReader.setLenient(true);
    AtomicInteger result = atomicIntegerAdapter.read(atomicIntegerReader);
    atomicIntegerReader = new JsonReader(new StringReader("123456789"));
    return result;
  }

  @Benchmark
  public AtomicLong benchmarkAtomicLongRead() throws IOException {
    atomicLongReader.setLenient(true);
    AtomicLong result = atomicLongAdapter.read(atomicLongReader);
    atomicLongReader = new JsonReader(new StringReader("1234567890123"));
    return result;
  }

  @Benchmark
  public AtomicBoolean benchmarkAtomicBooleanRead() throws IOException {
    atomicBooleanReader.setLenient(true);
    AtomicBoolean result = atomicBooleanAdapter.read(atomicBooleanReader);
    atomicBooleanReader = new JsonReader(new StringReader("true"));
    return result;
  }

  @Benchmark
  public AtomicIntegerArray benchmarkAtomicIntegerArrayRead() throws IOException {
    atomicIntegerArrayReader.setLenient(true);
    AtomicIntegerArray result = atomicIntegerArrayAdapter.read(atomicIntegerArrayReader);
    atomicIntegerArrayReader = new JsonReader(new StringReader("[1,2,3,4,5]"));
    return result;
  }

  @Benchmark
  public AtomicLongArray benchmarkAtomicLongArrayRead() throws IOException {
    atomicLongArrayReader.setLenient(true);
    AtomicLongArray result = atomicLongArrayAdapter.read(atomicLongArrayReader);
    atomicLongArrayReader = new JsonReader(new StringReader("[1234567890123,1234567890124]"));
    return result;
  }

  @Benchmark
  public Number benchmarkLongRead() throws IOException {
    longReader.setLenient(true);
    Number result = longAdapter.read(longReader);
    longReader = new JsonReader(new StringReader("1234567890123"));
    return result;
  }

  @Benchmark
  public Number benchmarkLongAsStringRead() throws IOException {
    longAsStringReader.setLenient(true);
    Number result = longAsStringAdapter.read(longAsStringReader);
    longAsStringReader = new JsonReader(new StringReader("1234567890123"));
    return result;
  }

  @Benchmark
  public Number benchmarkFloatRead() throws IOException {
    floatReader.setLenient(true);
    Number result = floatAdapter.read(floatReader);
    floatReader = new JsonReader(new StringReader("123.456"));
    return result;
  }

  @Benchmark
  public Number benchmarkFloatStrictRead() throws IOException {
    floatStrictReader.setLenient(true);
    Number result = floatStrictAdapter.read(floatStrictReader);
    floatStrictReader = new JsonReader(new StringReader("123.456"));
    return result;
  }

  @Benchmark
  public Number benchmarkDoubleRead() throws IOException {
    doubleReader.setLenient(true);
    Number result = doubleAdapter.read(doubleReader);
    doubleReader = new JsonReader(new StringReader("123.4567890123"));
    return result;
  }

  @Benchmark
  public Number benchmarkDoubleStrictRead() throws IOException {
    doubleStrictReader.setLenient(true);
    Number result = doubleStrictAdapter.read(doubleStrictReader);
    doubleStrictReader = new JsonReader(new StringReader("123.4567890123"));
    return result;
  }

  @Benchmark
  public Character benchmarkCharacterRead() throws IOException {
    characterReader.setLenient(true);
    Character result = characterAdapter.read(characterReader);
    characterReader = new JsonReader(new StringReader("\"a\""));
    return result;
  }

  @Benchmark
  public String benchmarkStringRead() throws IOException {
    stringReader.setLenient(true);
    String result = stringAdapter.read(stringReader);
    stringReader = new JsonReader(new StringReader("\"hello world\""));
    return result;
  }

  @Benchmark
  public BigDecimal benchmarkBigDecimalRead() throws IOException {
    bigDecimalReader.setLenient(true);
    BigDecimal result = bigDecimalAdapter.read(bigDecimalReader);
    bigDecimalReader = new JsonReader(new StringReader("\"1234567890.123456789\""));
    return result;
  }

  @Benchmark
  public BigInteger benchmarkBigIntegerRead() throws IOException {
    bigIntegerReader.setLenient(true);
    BigInteger result = bigIntegerAdapter.read(bigIntegerReader);
    bigIntegerReader = new JsonReader(new StringReader("\"12345678901234567890\""));
    return result;
  }

  @Benchmark
  public TypeAdapters.LazilyParsedNumber benchmarkLazilyParsedNumberRead() throws IOException {
    lazilyParsedNumberReader.setLenient(true);
    TypeAdapters.LazilyParsedNumber result = lazilyParsedNumberAdapter.read(lazilyParsedNumberReader);
    lazilyParsedNumberReader = new JsonReader(new StringReader("\"1234567890.123456789\""));
    return result;
  }

  @Benchmark
  public StringBuilder benchmarkStringBuilderRead() throws IOException {
    stringBuilderReader.setLenient(true);
    StringBuilder result = stringBuilderAdapter.read(stringBuilderReader);
    stringBuilderReader = new JsonReader(new StringReader("\"string builder\""));
    return result;
  }

  @Benchmark
  public StringBuffer benchmarkStringBufferRead() throws IOException {
    stringBufferReader.setLenient(true);
    StringBuffer result = stringBufferAdapter.read(stringBufferReader);
    stringBufferReader = new JsonReader(new StringReader("\"string buffer\""));
    return result;
  }

  @Benchmark
  public URL benchmarkUrlRead() throws IOException {
    urlReader.setLenient(true);
    URL result = urlAdapter.read(urlReader);
    urlReader = new JsonReader(new StringReader("\"http://example.com\""));
    return result;
  }

  @Benchmark
  public URI benchmarkUriRead() throws IOException {
    uriReader.setLenient(true);
    URI result = uriAdapter.read(uriReader);
    uriReader = new JsonReader(new StringReader("\"http://example.com\""));
    return result;
  }

  @Benchmark
  public InetAddress benchmarkInetAddressRead() throws IOException {
    inetAddressReader.setLenient(true);
    InetAddress result = inetAddressAdapter.read(inetAddressReader);
    inetAddressReader = new JsonReader(new StringReader("\"127.0.0.1\""));
    return result;
  }

  @Benchmark
  public UUID benchmarkUuidRead() throws IOException {
    uuidReader.setLenient(true);
    UUID result = uuidAdapter.read(uuidReader);
    uuidReader = new JsonReader(new StringReader("\"123e4567-e89b-12d3-a456-426614174000\""));
    return result;
  }

  @Benchmark
  public Currency benchmarkCurrencyRead() throws IOException {
    currencyReader.setLenient(true);
    Currency result = currencyAdapter.read(currencyReader);
    currencyReader = new JsonReader(new StringReader("\"USD\""));
    return result;
  }

  @Benchmark
  public Calendar benchmarkCalendarRead() throws IOException {
    calendarReader.setLenient(true);
    Calendar result = calendarAdapter.read(calendarReader);
    calendarReader = new JsonReader(new StringReader("{\"year\":2023,\"month\":5,\"dayOfMonth\":15,\"hourOfDay\":12,\"minute\":30,\"second\":45}"));
    return result;
  }

  @Benchmark
  public Locale benchmarkLocaleRead() throws IOException {
    localeReader.setLenient(true);
    Locale result = localeAdapter.read(localeReader);
    localeReader = new JsonReader(new StringReader("\"en_US\""));
    return result;
  }
}
